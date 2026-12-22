/**
 * Edge Function: account-delete
 * POST /functions/v1/account-delete
 *
 * Permanent self-service account deletion (GDPR & app-store compliant).
 * Deletes push tokens, privacy settings, interests, pending invitations,
 * connections, notifications, and avatar storage objects; anonymizes profile;
 * soft-marks users.account_status = 'deleted'; ejects from active LiveKit rooms;
 * and removes auth credentials via auth.admin.deleteUser(uid).
 */

import { getServiceClient, requireAuth } from "../_shared/auth.ts";
import {
  assertCorsAllowed,
  handlePreflight,
  resolveCors,
} from "../_shared/cors.ts";
import {
  AppError,
  assertMethod,
  errorResponse,
  getRequestId,
  jsonResponse,
} from "../_shared/errors.ts";
import {
  isLiveKitConfigured,
  LiveKitRoomServiceClient,
  LiveKitTwirpError,
} from "../_shared/livekit.ts";
import { createLogger } from "../_shared/logger.ts";
import { enforceRateLimit } from "../_shared/rateLimit.ts";
import { assertSafeString, parseJsonBody } from "../_shared/validation.ts";

const CONFIRMATION_PHRASE = "DELETE MY ACCOUNT";
const AVATARS_BUCKET = "avatars";

Deno.serve(async (req: Request): Promise<Response> => {
  const requestId = getRequestId(req);
  const cors = resolveCors(req);
  const log = createLogger("account-delete", requestId);

  const preflight = handlePreflight(req, cors, requestId);
  if (preflight) return preflight;

  try {
    assertCorsAllowed(cors);
    assertMethod(req, "POST");

    const serviceClient = getServiceClient();
    const auth = await requireAuth(req, serviceClient);

    const rate = await enforceRateLimit(serviceClient, {
      key: `account_delete:${auth.userId}`,
      maxHits: 3,
      windowSeconds: 3600,
    });

    const body = await parseJsonBody(req, 2048);
    const confirmation = assertSafeString(body.confirmation, "confirmation", {
      min: 1,
      max: 64,
    });

    if (confirmation !== CONFIRMATION_PHRASE) {
      throw new AppError(
        400,
        "INVALID_INPUT",
        `Confirmation phrase must match exactly: "${CONFIRMATION_PHRASE}".`,
      );
    }

    const uid = auth.userId;
    const deletedAt = new Date().toISOString();

    // 1. Eject from any active LiveKit rooms and mark participation left
    const { data: activeRooms } = await serviceClient
      .from("room_participants")
      .select("room_id")
      .eq("user_id", uid)
      .is("left_at", null);

    if (activeRooms && activeRooms.length > 0) {
      const roomIds = activeRooms.map((r) => r.room_id as string);
      await serviceClient
        .from("room_participants")
        .update({ status: "left", left_at: deletedAt })
        .eq("user_id", uid)
        .in("room_id", roomIds);

      if (isLiveKitConfigured()) {
        const { data: rooms } = await serviceClient
          .from("rooms")
          .select("id, livekit_room_name")
          .in("id", roomIds);
        const lk = new LiveKitRoomServiceClient();
        for (const room of rooms ?? []) {
          const roomName =
            typeof room.livekit_room_name === "string" &&
            room.livekit_room_name.trim()
              ? room.livekit_room_name.trim()
              : `hearth-${room.id}`;
          try {
            await lk.removeParticipant(roomName, uid);
          } catch (err) {
            if (!(err instanceof LiveKitTwirpError && err.isNotFound)) {
              log.warn("livekit_remove_on_delete_failed", {
                roomId: room.id,
              });
            }
          }
        }
      }
    }

    // 2. Delete personal data tables (keeping integrity-safe moderation logs)
    const cleanupErrors: string[] = [];

    const runCleanup = async (
      label: string,
      promise: PromiseLike<{ error: { message: string } | null }>,
    ): Promise<void> => {
      const { error } = await promise;
      if (error) {
        cleanupErrors.push(label);
        log.error("cleanup_step_failed", { step: label, error: error.message });
      }
    };

    await runCleanup(
      "push_tokens",
      serviceClient.from("push_tokens").delete().eq("user_id", uid),
    );
    await runCleanup(
      "user_privacy_settings",
      serviceClient.from("user_privacy_settings").delete().eq("user_id", uid),
    );
    await runCleanup(
      "user_interests",
      serviceClient.from("user_interests").delete().eq("user_id", uid),
    );
    await runCleanup(
      "notifications",
      serviceClient.from("notifications").delete().eq("user_id", uid),
    );
    await runCleanup(
      "invitations",
      serviceClient
        .from("invitations")
        .delete()
        .eq("status", "pending")
        .or(`inviter_id.eq.${uid},invitee_id.eq.${uid}`),
    );
    await runCleanup(
      "connections",
      serviceClient
        .from("connections")
        .delete()
        .or(`user_a.eq.${uid},user_b.eq.${uid}`),
    );
    // Preserve 'banned' status rows to prevent accidental ban audit loss; mark others left.
    await runCleanup(
      "community_memberships",
      serviceClient
        .from("community_memberships")
        .update({ status: "left" })
        .eq("user_id", uid)
        .neq("status", "banned"),
    );

    // 3. Delete avatar storage objects (best-effort)
    try {
      const { data: avatarFiles } = await serviceClient.storage
        .from(AVATARS_BUCKET)
        .list(uid, { limit: 100 });

      if (avatarFiles && avatarFiles.length > 0) {
        const paths = avatarFiles
          .filter((f) => typeof f.name === "string" && f.name.length > 0)
          .map((f) => `${uid}/${f.name}`);
        if (paths.length > 0) {
          await serviceClient.storage.from(AVATARS_BUCKET).remove(paths);
        }
      }
    } catch {
      log.warn("avatar_storage_cleanup_skipped", { userId: uid });
    }

    // 4. Anonymize public.profiles
    await runCleanup(
      "profiles_anonymize",
      serviceClient
        .from("profiles")
        .update({
          display_name: "Deleted User",
          username: null,
          bio: "",
          avatar_url: null,
          languages: [],
          onboarding_completed: false,
        })
        .eq("user_id", uid),
    );

    // 5. Soft-mark public.users as deleted
    await runCleanup(
      "users_mark_deleted",
      serviceClient
        .from("users")
        .update({
          account_status: "deleted",
          suspended_until: null,
        })
        .eq("id", uid),
    );

    if (cleanupErrors.length > 0) {
      throw new AppError(
        500,
        "INTERNAL_ERROR",
        "Account deletion encountered a data cleanup error. Please retry.",
      );
    }

    // 6. Revoke sessions and delete auth.users credentials
    const { error: deleteAuthErr } = await serviceClient.auth.admin.deleteUser(
      uid,
    );
    if (deleteAuthErr) {
      log.error("auth_admin_delete_failed", {
        userId: uid,
        error: deleteAuthErr.message,
      });
      throw new AppError(
        500,
        "INTERNAL_ERROR",
        "Personal data was anonymized, but auth credential removal failed. Please contact support.",
      );
    }

    log.info("account_deleted", { userId: uid, deletedAt });

    return jsonResponse(
      { ok: true, deletedAt },
      200,
      { ...cors.headers, ...rate.headers },
      requestId,
    );
  } catch (err) {
    if (err instanceof AppError) {
      log.warn("request_rejected", { code: err.code, status: err.status });
    } else {
      log.error("unhandled_error", { error: err });
    }
    return errorResponse(err, requestId, cors.headers);
  }
});
