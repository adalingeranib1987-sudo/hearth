/**
 * Edge Function: moderation-action
 * POST /functions/v1/moderation-action
 *
 * Platform moderator / administrator action endpoint for /admin dashboard.
 * Enforces role hierarchy, mutates target records, ejects suspended users from
 * active LiveKit rooms, sends optional moderation notices, and writes immutable
 * audit entries in `public.moderation_actions`.
 */

import {
  getServiceClient,
  requireAuth,
  requirePlatformAdmin,
  requirePlatformModerator,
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
import {
  isLiveKitConfigured,
  LiveKitRoomServiceClient,
  LiveKitTwirpError,
} from "../_shared/livekit.ts";
import { createLogger } from "../_shared/logger.ts";
import { enforceRateLimit } from "../_shared/rateLimit.ts";
import {
  assertEnum,
  assertOptionalInt,
  assertOptionalUuidV4,
  assertSafeString,
  parseJsonBody,
} from "../_shared/validation.ts";

const MODERATION_ACTIONS = [
  "resolve_report",
  "dismiss_report",
  "assign_report",
  "suspend_user",
  "unsuspend_user",
  "ban_from_community",
  "unban_from_community",
  "delete_message",
  "archive_community",
] as const;

type ModerationAction = (typeof MODERATION_ACTIONS)[number];

async function ejectUserFromRooms(
  serviceClient: ReturnType<typeof getServiceClient>,
  userId: string,
  communityId?: string,
): Promise<{ removedRooms: number; livekitConfigured: boolean }> {
  const { data: activeRows } = await serviceClient
    .from("room_participants")
    .select("room_id")
    .eq("user_id", userId)
    .is("left_at", null);

  if (!activeRows || activeRows.length === 0) {
    return { removedRooms: 0, livekitConfigured: isLiveKitConfigured() };
  }

  let roomIds = activeRows.map((r) => r.room_id as string);
  if (communityId) {
    const { data: commRooms } = await serviceClient
      .from("rooms")
      .select("id")
      .eq("community_id", communityId)
      .in("id", roomIds);
    roomIds = (commRooms ?? []).map((r) => r.id as string);
  }

  if (roomIds.length === 0) {
    return { removedRooms: 0, livekitConfigured: isLiveKitConfigured() };
  }

  const nowIso = new Date().toISOString();
  await serviceClient
    .from("room_participants")
    .update({ status: "removed", left_at: nowIso })
    .eq("user_id", userId)
    .in("room_id", roomIds);

  const lkConfigured = isLiveKitConfigured();
  if (!lkConfigured) {
    return { removedRooms: roomIds.length, livekitConfigured: false };
  }

  const { data: rooms } = await serviceClient
    .from("rooms")
    .select("id, livekit_room_name")
    .in("id", roomIds);

  const lk = new LiveKitRoomServiceClient();
  for (const room of rooms ?? []) {
    const roomName =
      typeof room.livekit_room_name === "string" && room.livekit_room_name.trim()
        ? room.livekit_room_name.trim()
        : `hearth-${room.id}`;
    try {
      await lk.removeParticipant(roomName, userId);
    } catch (err) {
      if (!(err instanceof LiveKitTwirpError && err.isNotFound)) {
        // Best-effort LiveKit removal; DB participation already marked removed.
        continue;
      }
    }
  }

  return { removedRooms: roomIds.length, livekitConfigured: true };
}

Deno.serve(async (req: Request): Promise<Response> => {
  const requestId = getRequestId(req);
  const cors = resolveCors(req);
  const log = createLogger("moderation-action", requestId);

  const preflight = handlePreflight(req, cors, requestId);
  if (preflight) return preflight;

  try {
    assertCorsAllowed(cors);
    assertMethod(req, "POST");

    const serviceClient = getServiceClient();
    const auth = await requireAuth(req, serviceClient);
    requirePlatformModerator(auth);

    const rate = await enforceRateLimit(serviceClient, {
      key: `mod_action:${auth.userId}`,
      maxHits: 60,
      windowSeconds: 60,
    });

    const body = await parseJsonBody(req, 16_384);
    const action = assertEnum<typeof MODERATION_ACTIONS>(
      body.action,
      "action",
      MODERATION_ACTIONS,
    );
    const reportId = assertOptionalUuidV4(body.reportId, "reportId");
    const targetUserId = assertOptionalUuidV4(body.targetUserId, "targetUserId");
    const targetCommunityId = assertOptionalUuidV4(
      body.targetCommunityId,
      "targetCommunityId",
    );
    const targetMessageId = assertOptionalUuidV4(
      body.targetMessageId,
      "targetMessageId",
    );
    const durationHours = assertOptionalInt(body.durationHours, "durationHours", {
      min: 1,
      max: 8760,
    });
    const reason = assertSafeString(body.reason, "reason", {
      min: 5,
      max: 1000,
      allowNewlines: true,
    });

    const nowIso = new Date().toISOString();
    let expiresAt: string | null = null;
    const auditMetadata: Record<string, unknown> = { requestId };

    const assertTargetHierarchy = async (uid: string): Promise<void> => {
      if (uid === auth.userId) {
        throw new AppError(
          403,
          "ROLE_HIERARCHY_DENIED",
          "You cannot execute this moderation action on your own account.",
        );
      }
      const { data: targetUser, error } = await serviceClient
        .from("users")
        .select("id, platform_role, account_status")
        .eq("id", uid)
        .maybeSingle();

      if (error || !targetUser) {
        throw new AppError(404, "NOT_FOUND", "Target user was not found.");
      }

      if (
        (targetUser.platform_role === "platform_moderator" ||
          targetUser.platform_role === "platform_admin") &&
        auth.platformRole !== "platform_admin"
      ) {
        throw new AppError(
          403,
          "ROLE_HIERARCHY_DENIED",
          "Only a platform administrator can suspend or reinstate another moderator or administrator.",
        );
      }
    };

    const insertNotice = async (
      recipientId: string,
      title: string,
      noticeBody: string,
    ): Promise<void> => {
      await serviceClient.from("notifications").insert({
        user_id: recipientId,
        type: "moderation_notice",
        title,
        body: noticeBody,
        data: { route: "/guidelines" },
      });
    };

    switch (action as ModerationAction) {
      case "resolve_report":
      case "dismiss_report": {
        if (!reportId) {
          throw new AppError(
            400,
            "INVALID_INPUT",
            `Field 'reportId' is required for '${action}'.`,
          );
        }
        const nextStatus = action === "resolve_report" ? "resolved" : "dismissed";
        const { data: updated, error } = await serviceClient
          .from("reports")
          .update({
            status: nextStatus,
            assigned_moderator_id: auth.userId,
            resolution_note: reason,
          })
          .eq("id", reportId)
          .select("id")
          .maybeSingle();

        if (error) {
          throw new AppError(500, "INTERNAL_ERROR", "Unable to update report.");
        }
        if (!updated) {
          throw new AppError(404, "NOT_FOUND", "Report was not found.");
        }
        auditMetadata.reportStatus = nextStatus;
        break;
      }

      case "assign_report": {
        if (!reportId) {
          throw new AppError(
            400,
            "INVALID_INPUT",
            "Field 'reportId' is required for 'assign_report'.",
          );
        }
        const assigneeId = targetUserId ?? auth.userId;
        const { data: assignee } = await serviceClient
          .from("users")
          .select("id, platform_role, account_status")
          .eq("id", assigneeId)
          .maybeSingle();

        if (
          !assignee ||
          assignee.account_status !== "active" ||
          (assignee.platform_role !== "platform_moderator" &&
            assignee.platform_role !== "platform_admin")
        ) {
          throw new AppError(
            400,
            "INVALID_INPUT",
            "Report assignee must be an active platform moderator or administrator.",
          );
        }

        const { data: updated, error } = await serviceClient
          .from("reports")
          .update({
            status: "under_review",
            assigned_moderator_id: assigneeId,
          })
          .eq("id", reportId)
          .select("id")
          .maybeSingle();

        if (error) {
          throw new AppError(500, "INTERNAL_ERROR", "Unable to assign report.");
        }
        if (!updated) {
          throw new AppError(404, "NOT_FOUND", "Report was not found.");
        }
        auditMetadata.assigneeId = assigneeId;
        break;
      }

      case "suspend_user": {
        if (!targetUserId) {
          throw new AppError(
            400,
            "INVALID_INPUT",
            "Field 'targetUserId' is required for 'suspend_user'.",
          );
        }
        await assertTargetHierarchy(targetUserId);

        if (!durationHours && auth.platformRole !== "platform_admin") {
          throw new AppError(
            403,
            "ROLE_HIERARCHY_DENIED",
            "Only a platform administrator can issue an indefinite suspension. Specify durationHours.",
          );
        }

        expiresAt = durationHours
          ? new Date(Date.now() + durationHours * 3600_000).toISOString()
          : null;

        const { error: updErr } = await serviceClient
          .from("users")
          .update({
            account_status: "suspended",
            suspended_until: expiresAt,
          })
          .eq("id", targetUserId);

        if (updErr) {
          throw new AppError(500, "INTERNAL_ERROR", "Unable to suspend user.");
        }

        const ejection = await ejectUserFromRooms(serviceClient, targetUserId);
        auditMetadata.durationHours = durationHours ?? null;
        auditMetadata.removedRooms = ejection.removedRooms;
        auditMetadata.livekitConfigured = ejection.livekitConfigured;

        await insertNotice(
          targetUserId,
          "Account suspended",
          expiresAt
            ? `Your account has been suspended until ${expiresAt}. Review the community guidelines or contact support to appeal.`
            : "Your account has been indefinitely suspended pending review.",
        );
        break;
      }

      case "unsuspend_user": {
        if (!targetUserId) {
          throw new AppError(
            400,
            "INVALID_INPUT",
            "Field 'targetUserId' is required for 'unsuspend_user'.",
          );
        }
        await assertTargetHierarchy(targetUserId);

        const { error: updErr } = await serviceClient
          .from("users")
          .update({
            account_status: "active",
            suspended_until: null,
          })
          .eq("id", targetUserId);

        if (updErr) {
          throw new AppError(500, "INTERNAL_ERROR", "Unable to unsuspend user.");
        }

        await insertNotice(
          targetUserId,
          "Account restored",
          "Your account suspension has been lifted. Please continue following community guidelines.",
        );
        break;
      }

      case "ban_from_community": {
        if (!targetUserId || !targetCommunityId) {
          throw new AppError(
            400,
            "INVALID_INPUT",
            "Fields 'targetUserId' and 'targetCommunityId' are required for 'ban_from_community'.",
          );
        }
        await assertTargetHierarchy(targetUserId);

        const { error: banErr } = await serviceClient
          .from("community_memberships")
          .upsert(
            {
              community_id: targetCommunityId,
              user_id: targetUserId,
              role: "member",
              status: "banned",
            },
            { onConflict: "community_id,user_id" },
          );

        if (banErr) {
          throw new AppError(
            500,
            "INTERNAL_ERROR",
            "Unable to ban user from community.",
          );
        }

        const ejection = await ejectUserFromRooms(
          serviceClient,
          targetUserId,
          targetCommunityId,
        );
        auditMetadata.removedRooms = ejection.removedRooms;
        auditMetadata.livekitConfigured = ejection.livekitConfigured;

        await insertNotice(
          targetUserId,
          "Community access removed",
          "You have been removed from a community by platform moderation.",
        );
        break;
      }

      case "unban_from_community": {
        if (!targetUserId || !targetCommunityId) {
          throw new AppError(
            400,
            "INVALID_INPUT",
            "Fields 'targetUserId' and 'targetCommunityId' are required for 'unban_from_community'.",
          );
        }
        const { error: unbanErr } = await serviceClient
          .from("community_memberships")
          .update({ status: "left" })
          .eq("community_id", targetCommunityId)
          .eq("user_id", targetUserId)
          .eq("status", "banned");

        if (unbanErr) {
          throw new AppError(
            500,
            "INTERNAL_ERROR",
            "Unable to unban user from community.",
          );
        }
        break;
      }

      case "delete_message": {
        if (!targetMessageId) {
          throw new AppError(
            400,
            "INVALID_INPUT",
            "Field 'targetMessageId' is required for 'delete_message'.",
          );
        }
        const { data: msg, error: msgErr } = await serviceClient
          .from("messages")
          .update({
            deleted_at: nowIso,
            deleted_by: auth.userId,
          })
          .eq("id", targetMessageId)
          .select("id, community_id, room_id, author_id")
          .maybeSingle();

        if (msgErr) {
          throw new AppError(500, "INTERNAL_ERROR", "Unable to delete message.");
        }
        if (!msg) {
          throw new AppError(404, "NOT_FOUND", "Message was not found.");
        }
        auditMetadata.messageId = targetMessageId;
        auditMetadata.messageCommunityId = msg.community_id;
        auditMetadata.messageRoomId = msg.room_id ?? null;
        break;
      }

      case "archive_community": {
        // PRD §2 restricts community takedowns/visibility management to platform_admin.
        requirePlatformAdmin(auth);
        if (!targetCommunityId) {
          throw new AppError(
            400,
            "INVALID_INPUT",
            "Field 'targetCommunityId' is required for 'archive_community'.",
          );
        }

        const { data: comm, error: commErr } = await serviceClient
          .from("communities")
          .update({ is_archived: true })
          .eq("id", targetCommunityId)
          .select("id")
          .maybeSingle();

        if (commErr) {
          throw new AppError(
            500,
            "INTERNAL_ERROR",
            "Unable to archive community.",
          );
        }
        if (!comm) {
          throw new AppError(404, "NOT_FOUND", "Community was not found.");
        }

        await serviceClient
          .from("rooms")
          .update({ status: "ended", is_locked: false, ended_at: nowIso })
          .eq("community_id", targetCommunityId)
          .in("status", ["scheduled", "live", "locked"]);
        break;
      }
    }

    const { data: auditRow, error: auditErr } = await serviceClient
      .from("moderation_actions")
      .insert({
        actor_id: auth.userId,
        action_type: action,
        target_user_id: targetUserId ?? null,
        target_community_id:
          targetCommunityId ??
          (typeof auditMetadata.messageCommunityId === "string"
            ? auditMetadata.messageCommunityId
            : null),
        report_id: reportId ?? null,
        reason,
        metadata: auditMetadata,
        expires_at: expiresAt,
      })
      .select("id")
      .single();

    if (auditErr || !auditRow?.id) {
      log.error("audit_log_write_failed", {
        action,
        actorId: auth.userId,
        error: auditErr?.message,
      });
      throw new AppError(
        500,
        "INTERNAL_ERROR",
        "Moderation action succeeded but audit logging failed.",
      );
    }

    log.info("moderation_action_recorded", {
      actionId: auditRow.id,
      action,
      actorId: auth.userId,
      targetUserId: targetUserId ?? null,
      targetCommunityId: targetCommunityId ?? null,
      reportId: reportId ?? null,
    });

    return jsonResponse(
      { ok: true, actionId: auditRow.id },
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
