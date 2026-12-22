/**
 * Edge Function: room-control
 * POST /functions/v1/room-control
 *
 * Host, community moderator, or platform moderator controls over a video room:
 * mute_participant, remove_participant, lock_room, unlock_room, end_room, start_room.
 */

import {
  getServiceClient,
  isPlatformModeratorRole,
  requireAuth,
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
  assertOptionalSafeString,
  assertOptionalUuidV4,
  assertUuidV4,
  parseJsonBody,
} from "../_shared/validation.ts";

const ROOM_ACTIONS = [
  "mute_participant",
  "remove_participant",
  "lock_room",
  "unlock_room",
  "end_room",
  "start_room",
] as const;

type RoomAction = (typeof ROOM_ACTIONS)[number];

Deno.serve(async (req: Request): Promise<Response> => {
  const requestId = getRequestId(req);
  const cors = resolveCors(req);
  const log = createLogger("room-control", requestId);

  const preflight = handlePreflight(req, cors, requestId);
  if (preflight) return preflight;

  try {
    assertCorsAllowed(cors);
    assertMethod(req, "POST");

    const serviceClient = getServiceClient();
    const auth = await requireAuth(req, serviceClient);

    const rate = await enforceRateLimit(serviceClient, {
      key: `room_control:${auth.userId}`,
      maxHits: 30,
      windowSeconds: 60,
    });

    const body = await parseJsonBody(req, 8192);
    const roomId = assertUuidV4(body.roomId, "roomId");
    const action = assertEnum<typeof ROOM_ACTIONS>(
      body.action,
      "action",
      ROOM_ACTIONS,
    );
    const targetUserId = assertOptionalUuidV4(body.targetUserId, "targetUserId");
    const reason = assertOptionalSafeString(body.reason, "reason", {
      min: 1,
      max: 500,
    });

    if (
      (action === "mute_participant" || action === "remove_participant") &&
      !targetUserId
    ) {
      throw new AppError(
        400,
        "INVALID_INPUT",
        `Field 'targetUserId' is required for action '${action}'.`,
      );
    }

    const { data: room, error: roomErr } = await serviceClient
      .from("rooms")
      .select("id, community_id, host_id, livekit_room_name, status, is_locked")
      .eq("id", roomId)
      .maybeSingle();

    if (roomErr) {
      log.error("room_lookup_failed", { roomId, error: roomErr.message });
      throw new AppError(500, "INTERNAL_ERROR", "Unable to load room details.");
    }
    if (!room) {
      throw new AppError(404, "ROOM_NOT_FOUND", "Video room was not found.");
    }

    const isPlatformMod = isPlatformModeratorRole(auth.platformRole);
    const isPlatformAdmin = auth.platformRole === "platform_admin";
    const isHost = room.host_id === auth.userId;

    const { data: callerMembership } = await serviceClient
      .from("community_memberships")
      .select("role, status")
      .eq("community_id", room.community_id)
      .eq("user_id", auth.userId)
      .maybeSingle();

    const isCommunityOwner =
      callerMembership?.status === "active" && callerMembership.role === "owner";
    const isCommunityMod =
      callerMembership?.status === "active" &&
      (callerMembership.role === "owner" || callerMembership.role === "moderator");

    if (!isPlatformMod && !isHost && !isCommunityMod) {
      throw new AppError(
        403,
        "INSUFFICIENT_ROLE",
        "Only the room host, community moderators, or platform moderators can control this room.",
      );
    }

    // Enforce target role hierarchy for participant-level actions
    if (
      targetUserId &&
      (action === "mute_participant" || action === "remove_participant")
    ) {
      if (action === "remove_participant" && targetUserId === auth.userId) {
        throw new AppError(
          400,
          "INVALID_INPUT",
          "Use leave room to disconnect yourself instead of remove_participant.",
        );
      }

      const { data: targetUser } = await serviceClient
        .from("users")
        .select("id, platform_role")
        .eq("id", targetUserId)
        .maybeSingle();

      if (!targetUser) {
        throw new AppError(404, "NOT_FOUND", "Target user was not found.");
      }

      if (
        (targetUser.platform_role === "platform_admin" ||
          targetUser.platform_role === "platform_moderator") &&
        !isPlatformAdmin
      ) {
        throw new AppError(
          403,
          "ROLE_HIERARCHY_DENIED",
          "Only a platform administrator can moderate a platform moderator or administrator.",
        );
      }

      const { data: targetMembership } = await serviceClient
        .from("community_memberships")
        .select("role, status")
        .eq("community_id", room.community_id)
        .eq("user_id", targetUserId)
        .maybeSingle();

      if (
        targetMembership?.status === "active" &&
        targetMembership.role === "owner" &&
        !isPlatformMod &&
        !isCommunityOwner
      ) {
        throw new AppError(
          403,
          "ROLE_HIERARCHY_DENIED",
          "Community moderators cannot moderate the community owner.",
        );
      }
    }

    const roomName =
      typeof room.livekit_room_name === "string" && room.livekit_room_name.trim()
        ? room.livekit_room_name.trim()
        : `hearth-${room.id}`;

    const nowIso = new Date().toISOString();
    let auditAction: RoomAction | null = null;
    const responseExtra: Record<string, unknown> = {};

    const recordModerationAudit = async (
      actionType: RoomAction,
      metadata: Record<string, unknown> = {},
    ): Promise<void> => {
      const { error: auditErr } = await serviceClient
        .from("moderation_actions")
        .insert({
          actor_id: auth.userId,
          action_type: actionType,
          target_user_id: targetUserId ?? null,
          target_community_id: room.community_id,
          target_room_id: roomId,
          reason: reason ?? `Room control action: ${actionType}`,
          metadata: { ...metadata, requestId },
        });
      if (auditErr) {
        log.error("audit_insert_failed", {
          roomId,
          actionType,
          error: auditErr.message,
        });
      }
    };

    switch (action) {
      case "mute_participant": {
        if (room.status === "ended") {
          throw new AppError(409, "ROOM_ENDED", "Room has already ended.");
        }
        // Fail honestly with 503 LIVEKIT_UNCONFIGURED if LiveKit creds are missing.
        const lk = new LiveKitRoomServiceClient();
        let mutedTracks = 0;
        let participantPresent = true;
        try {
          mutedTracks = await lk.muteParticipantAudio(
            roomName,
            targetUserId!,
            true,
          );
        } catch (err) {
          if (err instanceof LiveKitTwirpError && err.isNotFound) {
            participantPresent = false;
          } else {
            throw err;
          }
        }

        await serviceClient
          .from("room_participants")
          .update({ is_muted_by_mod: true })
          .eq("room_id", roomId)
          .eq("user_id", targetUserId!);

        auditAction = "mute_participant";
        responseExtra.mutedTracks = mutedTracks;
        responseExtra.participantPresent = participantPresent;
        await recordModerationAudit(auditAction, {
          mutedTracks,
          participantPresent,
        });
        break;
      }

      case "remove_participant": {
        if (room.status === "ended") {
          throw new AppError(409, "ROOM_ENDED", "Room has already ended.");
        }
        // Fail honestly with 503 LIVEKIT_UNCONFIGURED if LiveKit creds are missing.
        const lk = new LiveKitRoomServiceClient();
        let removedFromLiveKit = true;
        try {
          await lk.removeParticipant(roomName, targetUserId!);
        } catch (err) {
          if (err instanceof LiveKitTwirpError && err.isNotFound) {
            removedFromLiveKit = false;
          } else {
            throw err;
          }
        }

        await serviceClient
          .from("room_participants")
          .update({ status: "removed", left_at: nowIso })
          .eq("room_id", roomId)
          .eq("user_id", targetUserId!);

        auditAction = "remove_participant";
        responseExtra.removedFromLiveKit = removedFromLiveKit;
        await recordModerationAudit(auditAction, { removedFromLiveKit });
        break;
      }

      case "lock_room": {
        if (room.status === "ended") {
          throw new AppError(409, "ROOM_ENDED", "Room has already ended.");
        }
        const { error: updErr } = await serviceClient
          .from("rooms")
          .update({ is_locked: true, status: "locked" })
          .eq("id", roomId);
        if (updErr) {
          throw new AppError(500, "INTERNAL_ERROR", "Unable to lock room.");
        }
        auditAction = "lock_room";
        await recordModerationAudit(auditAction);
        break;
      }

      case "unlock_room": {
        if (room.status === "ended") {
          throw new AppError(409, "ROOM_ENDED", "Room has already ended.");
        }
        const nextStatus = room.status === "scheduled" ? "scheduled" : "live";
        const { error: updErr } = await serviceClient
          .from("rooms")
          .update({ is_locked: false, status: nextStatus })
          .eq("id", roomId);
        if (updErr) {
          throw new AppError(500, "INTERNAL_ERROR", "Unable to unlock room.");
        }
        auditAction = "unlock_room";
        await recordModerationAudit(auditAction);
        break;
      }

      case "start_room": {
        if (room.status === "ended") {
          throw new AppError(409, "ROOM_ENDED", "Ended rooms cannot be restarted.");
        }
        const { error: updErr } = await serviceClient
          .from("rooms")
          .update({
            status: "live",
            is_locked: false,
            started_at: nowIso,
          })
          .eq("id", roomId);
        if (updErr) {
          throw new AppError(500, "INTERNAL_ERROR", "Unable to start room.");
        }
        responseExtra.status = "live";
        break;
      }

      case "end_room": {
        const { error: updErr } = await serviceClient
          .from("rooms")
          .update({
            status: "ended",
            is_locked: false,
            ended_at: nowIso,
          })
          .eq("id", roomId);
        if (updErr) {
          throw new AppError(500, "INTERNAL_ERROR", "Unable to end room.");
        }

        await serviceClient
          .from("room_participants")
          .update({ status: "left", left_at: nowIso })
          .eq("room_id", roomId)
          .is("left_at", null);

        let livekitDeleted = false;
        let livekitStatus = "LIVEKIT_UNCONFIGURED";
        if (isLiveKitConfigured()) {
          const lk = new LiveKitRoomServiceClient();
          try {
            await lk.deleteRoom(roomName);
            livekitDeleted = true;
            livekitStatus = "DELETED";
          } catch (err) {
            if (err instanceof LiveKitTwirpError && err.isNotFound) {
              livekitDeleted = false;
              livekitStatus = "NOT_FOUND";
            } else {
              log.warn("livekit_delete_room_failed", { roomId });
              livekitStatus = "LIVEKIT_ERROR";
            }
          }
        }

        responseExtra.livekitDeleted = livekitDeleted;
        responseExtra.livekitStatus = livekitStatus;
        auditAction = "end_room";
        await recordModerationAudit(auditAction, {
          livekitDeleted,
          livekitStatus,
        });
        break;
      }
    }

    log.info("room_control_executed", {
      roomId,
      action,
      actorId: auth.userId,
      targetUserId: targetUserId ?? null,
    });

    return jsonResponse(
      {
        ok: true,
        action,
        roomId,
        ...responseExtra,
      },
      200,
      { ...cors.headers, ...rate.headers },
      requestId,
    );
  } catch (err) {
    if (err instanceof AppError) {
      log.warn("request_rejected", { code: err.code, status: err.status });
    } else if (err instanceof LiveKitTwirpError) {
      log.error("livekit_twirp_error", {
        status: err.status,
        twirpCode: err.twirpCode,
      });
      return errorResponse(
        new AppError(
          502,
          "LIVEKIT_ERROR",
          "Video service failed to execute room control action.",
        ),
        requestId,
        cors.headers,
      );
    } else {
      log.error("unhandled_error", { error: err });
    }
    return errorResponse(err, requestId, cors.headers);
  }
});
