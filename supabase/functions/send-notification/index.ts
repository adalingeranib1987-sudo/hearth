/**
 * Edge Function: send-notification
 * POST /functions/v1/send-notification
 *
 * Persists an in-app notification row in `public.notifications` and attempts
 * FCM HTTP v1 push delivery respecting `user_privacy_settings` and `blocks`.
 * Automatically deletes UNREGISTERED/invalid tokens from `public.push_tokens`.
 * Returns honest `pushStatus: "FCM_UNCONFIGURED"` when FCM env vars are absent.
 */

import {
  getServiceClient,
  isPlatformModeratorRole,
  isServiceRoleRequest,
  requireAuth,
  type AuthContext,
} from "../_shared/auth.ts";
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
import { sendFcmPushBatch } from "../_shared/fcm.ts";
import { createLogger } from "../_shared/logger.ts";
import { enforceRateLimit } from "../_shared/rateLimit.ts";
import {
  assertEnum,
  assertSafeDataMap,
  assertSafeString,
  assertUuidV4,
  parseJsonBody,
} from "../_shared/validation.ts";

const NOTIFICATION_TYPES = [
  "room_live",
  "invite_received",
  "invite_accepted",
  "join_approved",
  "moderation_notice",
  "new_message",
] as const;

type NotificationType = (typeof NOTIFICATION_TYPES)[number];

const PRIVACY_TOGGLE_BY_TYPE: Partial<Record<NotificationType, string>> = {
  room_live: "notify_room_live",
  invite_received: "notify_invites",
  invite_accepted: "notify_invites",
  join_approved: "notify_join_approved",
  new_message: "notify_new_messages",
  moderation_notice: "notify_moderation",
};

function canonicalPair(a: string, b: string): [string, string] {
  return a < b ? [a, b] : [b, a];
}

Deno.serve(async (req: Request): Promise<Response> => {
  const requestId = getRequestId(req);
  const cors = resolveCors(req);
  const log = createLogger("send-notification", requestId);

  const preflight = handlePreflight(req, cors, requestId);
  if (preflight) return preflight;

  try {
    assertCorsAllowed(cors);
    assertMethod(req, "POST");

    const serviceClient = getServiceClient();
    const isInternalService = await isServiceRoleRequest(req);
    let auth: AuthContext | null = null;

    if (!isInternalService) {
      auth = await requireAuth(req, serviceClient);
    }

    const body = await parseJsonBody(req, 8192);
    const recipientUserId = assertUuidV4(body.recipientUserId, "recipientUserId");
    const type = assertEnum<typeof NOTIFICATION_TYPES>(
      body.type,
      "type",
      NOTIFICATION_TYPES,
    );
    const title = assertSafeString(body.title, "title", { min: 1, max: 120 });
    const messageBody = assertSafeString(body.body, "body", {
      min: 1,
      max: 300,
    });
    const data = assertSafeDataMap(body.data, "data", {
      maxEntries: 15,
      maxValueLen: 300,
    });

    const rate = await enforceRateLimit(
      serviceClient,
      isInternalService
        ? {
            key: `send_notif_svc:${recipientUserId}`,
            maxHits: 120,
            windowSeconds: 60,
          }
        : {
            key: `send_notif:${auth!.userId}`,
            maxHits: 20,
            windowSeconds: 60,
          },
    );

    // Ensure recipient exists and is not deleted
    const { data: recipient, error: recErr } = await serviceClient
      .from("users")
      .select("id, account_status")
      .eq("id", recipientUserId)
      .maybeSingle();

    if (recErr || !recipient) {
      throw new AppError(404, "NOT_FOUND", "Recipient user was not found.");
    }
    if (recipient.account_status === "deleted") {
      throw new AppError(
        409,
        "CONFLICT",
        "Cannot send notifications to a deleted account.",
      );
    }

    // Authorization & anti-harassment checks for non-service callers
    if (!isInternalService && auth) {
      const isPlatformMod = isPlatformModeratorRole(auth.platformRole);

      if (type === "moderation_notice" && !isPlatformMod) {
        throw new AppError(
          403,
          "INSUFFICIENT_ROLE",
          "Only platform moderators or administrators can send moderation notices.",
        );
      }

      if (type === "join_approved" && !isPlatformMod) {
        // Verify caller is an active owner/moderator in at least one community with recipient
        const { data: callerModComms } = await serviceClient
          .from("community_memberships")
          .select("community_id")
          .eq("user_id", auth.userId)
          .eq("status", "active")
          .in("role", ["owner", "moderator"]);

        const modCommIds = (callerModComms ?? []).map((r) => r.community_id as string);
        if (modCommIds.length === 0) {
          throw new AppError(
            403,
            "INSUFFICIENT_ROLE",
            "Only community moderators or platform moderators can send join approval notices.",
          );
        }

        const { data: shared } = await serviceClient
          .from("community_memberships")
          .select("community_id")
          .eq("user_id", recipientUserId)
          .in("community_id", modCommIds)
          .limit(1);

        if (!shared || shared.length === 0) {
          throw new AppError(
            403,
            "FORBIDDEN",
            "You can only notify members of communities you moderate.",
          );
        }
      }

      // Bidirectional block enforcement (bypassed only by platform moderation notices)
      if (
        auth.userId !== recipientUserId &&
        !(isPlatformMod && type === "moderation_notice")
      ) {
        const { data: blockRows, error: blockErr } = await serviceClient
          .from("blocks")
          .select("blocker_id")
          .or(
            `and(blocker_id.eq.${auth.userId},blocked_id.eq.${recipientUserId}),and(blocker_id.eq.${recipientUserId},blocked_id.eq.${auth.userId})`,
          )
          .limit(1);

        if (blockErr) {
          throw new AppError(
            500,
            "INTERNAL_ERROR",
            "Unable to verify block status.",
          );
        }
        if (blockRows && blockRows.length > 0) {
          throw new AppError(
            403,
            "USER_BLOCKED",
            "Cannot deliver notifications across a blocked relationship.",
          );
        }
      }

      // For peer-to-peer notification types, require a shared active community or accepted connection
      if (
        !isPlatformMod &&
        auth.userId !== recipientUserId &&
        (type === "room_live" ||
          type === "invite_received" ||
          type === "invite_accepted" ||
          type === "new_message")
      ) {
        const [userA, userB] = canonicalPair(auth.userId, recipientUserId);
        const { data: connRow } = await serviceClient
          .from("connections")
          .select("user_a")
          .eq("user_a", userA)
          .eq("user_b", userB)
          .maybeSingle();

        let hasRelationship = Boolean(connRow);
        if (!hasRelationship) {
          const { data: callerComms } = await serviceClient
            .from("community_memberships")
            .select("community_id")
            .eq("user_id", auth.userId)
            .eq("status", "active");

          const callerCommIds = (callerComms ?? []).map(
            (r) => r.community_id as string,
          );
          if (callerCommIds.length > 0) {
            const { data: sharedComm } = await serviceClient
              .from("community_memberships")
              .select("community_id")
              .eq("user_id", recipientUserId)
              .eq("status", "active")
              .in("community_id", callerCommIds)
              .limit(1);
            hasRelationship = Boolean(sharedComm && sharedComm.length > 0);
          }
        }

        if (!hasRelationship && type === "invite_received") {
          // Allow invite notifications only if an active pending invitation exists
          const { data: pendingInvite } = await serviceClient
            .from("invitations")
            .select("id")
            .eq("inviter_id", auth.userId)
            .eq("invitee_id", recipientUserId)
            .eq("status", "pending")
            .limit(1);
          hasRelationship = Boolean(pendingInvite && pendingInvite.length > 0);
        }

        if (!hasRelationship) {
          throw new AppError(
            403,
            "FORBIDDEN",
            "Notifications require a shared community, accepted connection, or pending invitation.",
          );
        }
      }
    }

    // Always persist the in-app notification row honestly
    const { data: notification, error: insertErr } = await serviceClient
      .from("notifications")
      .insert({
        user_id: recipientUserId,
        type,
        title,
        body: messageBody,
        data,
      })
      .select("id")
      .single();

    if (insertErr || !notification?.id) {
      log.error("notification_insert_failed", {
        recipientUserId,
        type,
        error: insertErr?.message,
      });
      throw new AppError(
        500,
        "INTERNAL_ERROR",
        "Unable to persist notification.",
      );
    }

    // Respect recipient push notification preferences
    let pushAllowedByPrefs = true;
    const { data: privacy } = await serviceClient
      .from("user_privacy_settings")
      .select("*")
      .eq("user_id", recipientUserId)
      .maybeSingle();

    if (privacy && type !== "moderation_notice") {
      const toggleKey = PRIVACY_TOGGLE_BY_TYPE[type];
      if (toggleKey && privacy[toggleKey] === false) {
        pushAllowedByPrefs = false;
      }
    }

    let pushSent = 0;
    let pushFailed = 0;
    let pushSkipped = false;
    let pushStatus = "SENT";
    let invalidTokensRemoved = 0;

    if (!pushAllowedByPrefs) {
      pushSkipped = true;
      pushStatus = "PREFERENCE_DISABLED";
    } else {
      const { data: tokenRows, error: tokErr } = await serviceClient
        .from("push_tokens")
        .select("token")
        .eq("user_id", recipientUserId);

      if (tokErr) {
        log.warn("push_tokens_fetch_failed", { recipientUserId });
        pushSkipped = true;
        pushStatus = "FAILED";
      } else {
        const tokens = (tokenRows ?? [])
          .map((r) => r.token as string)
          .filter((t) => typeof t === "string" && t.length > 0);

        const batch = await sendFcmPushBatch(tokens, {
          title,
          body: messageBody,
          data: { ...data, notificationId: notification.id as string, type },
        });

        pushSent = batch.sentCount;
        pushFailed = batch.failedCount;
        pushStatus = batch.status;
        pushSkipped = !batch.configured || batch.status === "NO_TOKENS";

        if (batch.invalidTokens.length > 0) {
          const { error: delErr } = await serviceClient
            .from("push_tokens")
            .delete()
            .eq("user_id", recipientUserId)
            .in("token", batch.invalidTokens);
          if (!delErr) {
            invalidTokensRemoved = batch.invalidTokens.length;
          }
        }
      }
    }

    log.info("notification_processed", {
      notificationId: notification.id,
      recipientUserId,
      type,
      pushSent,
      pushFailed,
      pushSkipped,
      pushStatus,
      invalidTokensRemoved,
    });

    return jsonResponse(
      {
        ok: true,
        notificationId: notification.id,
        pushSent,
        pushFailed,
        pushSkipped,
        pushStatus,
        invalidTokensRemoved,
      },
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
