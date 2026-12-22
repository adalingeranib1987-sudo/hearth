import { authenticateApiRequest, enforceRateLimit } from "@/lib/auth-guards";
import { AppError, errorResponse, getRequestId, jsonResponse } from "@/lib/errors";
import { livekitRemoveParticipant } from "@/lib/livekit-server";
import { createLogger } from "@/lib/logger";
import { parseJsonBody, verifyRequestOrigin } from "@/lib/security";
import { accountDeleteRequestSchema } from "@/lib/validation";

export const dynamic = "force-dynamic";

export async function POST(req: Request): Promise<Response> {
  const requestId = getRequestId(req);
  const log = createLogger("/api/account/delete", requestId);

  try {
    verifyRequestOrigin(req);

    const body = await parseJsonBody(req);
    const parsed = accountDeleteRequestSchema.safeParse(body);
    if (!parsed.success) {
      throw new AppError(
        400,
        "INVALID_INPUT",
        parsed.error.issues[0]?.message ||
          'Confirmation must equal "DELETE MY ACCOUNT".',
      );
    }

    // Allow even suspended users to exercise GDPR right to delete their own account
    const ctx = await authenticateApiRequest(req, { allowSuspended: true });
    const { adminClient, userId } = ctx;

    // Rate limit: 3 deletion attempts / hour per user
    await enforceRateLimit(adminClient, `account_delete:${userId}`, 3, 3600);

    // 1. Remove user from any active LiveKit rooms (best-effort)
    const { data: activeSessions } = await adminClient
      .from("room_participants")
      .select("room_id, rooms(livekit_room_name)")
      .eq("user_id", userId)
      .eq("status", "joined")
      .is("left_at", null);

    for (const session of activeSessions || []) {
      const roomObj = Array.isArray(session.rooms) ? session.rooms[0] : session.rooms;
      const lkName = (roomObj as { livekit_room_name?: string } | null)
        ?.livekit_room_name;
      if (lkName) {
        try {
          await livekitRemoveParticipant(lkName, userId);
        } catch {
          // ignore if LiveKit is unconfigured or user already disconnected
        }
      }
      await adminClient
        .from("room_participants")
        .update({ status: "left", left_at: new Date().toISOString() })
        .eq("room_id", session.room_id)
        .eq("user_id", userId);
    }

    // 2. Delete mutable personal rows
    await Promise.all([
      adminClient.from("push_tokens").delete().eq("user_id", userId),
      adminClient.from("user_privacy_settings").delete().eq("user_id", userId),
      adminClient.from("user_interests").delete().eq("user_id", userId),
      adminClient.from("notifications").delete().eq("user_id", userId),
      adminClient
        .from("invitations")
        .delete()
        .or(`inviter_id.eq.${userId},invitee_id.eq.${userId}`),
      adminClient
        .from("connections")
        .delete()
        .or(`user_a.eq.${userId},user_b.eq.${userId}`),
      adminClient
        .from("blocks")
        .delete()
        .or(`blocker_id.eq.${userId},blocked_id.eq.${userId}`),
    ]);

    // 3. Anonymize profile so existing community threads stay intact without PII
    const anonymizedHandle = `deleted_${userId.replace(/-/g, "").slice(0, 12)}`;
    await adminClient
      .from("profiles")
      .update({
        display_name: "Deleted User",
        username: anonymizedHandle,
        bio: "",
        avatar_url: null,
        languages: [],
        onboarding_completed: false,
      })
      .eq("user_id", userId);

    // 4. Mark application user row as deleted
    await adminClient
      .from("users")
      .update({
        account_status: "deleted",
        suspended_until: null,
      })
      .eq("id", userId);

    // 5. Remove avatar files from Storage (best-effort)
    try {
      const { data: files } = await adminClient.storage
        .from("avatars")
        .list(userId);
      if (files && files.length > 0) {
        await adminClient.storage
          .from("avatars")
          .remove(files.map((f) => `${userId}/${f.name}`));
      }
    } catch {
      // Storage bucket may not be populated yet
    }

    // 6. Revoke auth credentials via admin API
    const { error: deleteErr } = await adminClient.auth.admin.deleteUser(userId);
    if (deleteErr) {
      log.error("auth_admin_delete_failed", { userId, err: deleteErr });
      throw new AppError(
        500,
        "INTERNAL_ERROR",
        "Profile data was anonymized, but removing auth credentials failed. Please contact support.",
      );
    }

    const deletedAt = new Date().toISOString();
    log.info("account_deleted", { userId, deletedAt });

    return jsonResponse({ ok: true, deletedAt }, 200, {}, requestId);
  } catch (err) {
    log.warn("account_delete_failed", { err });
    return errorResponse(err, requestId);
  }
}
