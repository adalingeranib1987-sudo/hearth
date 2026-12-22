import { authenticateApiRequest, enforceRateLimit } from "@/lib/auth-guards";
import { AppError, errorResponse, getRequestId, jsonResponse } from "@/lib/errors";
import {
  livekitDeleteRoom,
  livekitMuteParticipant,
  livekitRemoveParticipant,
} from "@/lib/livekit-server";
import { createLogger } from "@/lib/logger";
import {
  isPlatformModeratorRole,
  isValidUuid,
  parseJsonBody,
  verifyRequestOrigin,
} from "@/lib/security";
import { roomControlRequestSchema } from "@/lib/validation";

export const dynamic = "force-dynamic";

export async function POST(
  req: Request,
  context: { params: Promise<{ roomId: string }> },
): Promise<Response> {
  const requestId = getRequestId(req);
  const log = createLogger("/api/rooms/[roomId]/control", requestId);

  try {
    verifyRequestOrigin(req);

    const { roomId } = await context.params;
    if (!isValidUuid(roomId)) {
      throw new AppError(400, "INVALID_INPUT", "Invalid roomId parameter.");
    }

    const body = await parseJsonBody(req);
    const parsed = roomControlRequestSchema.safeParse(body);
    if (!parsed.success) {
      throw new AppError(
        400,
        "INVALID_INPUT",
        parsed.error.issues[0]?.message || "Invalid room control payload.",
      );
    }

    const { action, targetUserId, reason } = parsed.data;
    const ctx = await authenticateApiRequest(req);
    const { adminClient, userId, platformRole } = ctx;

    // Rate limit: 30 room control actions / 60s per moderator
    await enforceRateLimit(adminClient, `room_control:${userId}`, 30, 60);

    const { data: room, error: roomErr } = await adminClient
      .from("rooms")
      .select("id, community_id, host_id, livekit_room_name, status, is_locked")
      .eq("id", roomId)
      .maybeSingle();

    if (roomErr || !room) {
      throw new AppError(404, "ROOM_NOT_FOUND", "Room not found.");
    }

    const { data: membership } = await adminClient
      .from("community_memberships")
      .select("role, status")
      .eq("community_id", room.community_id)
      .eq("user_id", userId)
      .maybeSingle();

    const isPlatformMod = isPlatformModeratorRole(platformRole);
    const isCommunityMod =
      membership?.status === "active" &&
      (membership.role === "owner" || membership.role === "moderator");
    const isHost = room.host_id === userId;

    if (!isHost && !isCommunityMod && !isPlatformMod) {
      throw new AppError(
        403,
        "INSUFFICIENT_ROLE",
        "Only the room host, community moderator, or platform moderator can control this room.",
      );
    }

    // Target role hierarchy parity with supabase/functions/room-control/index.ts
    if (action === "mute_participant" || action === "remove_participant") {
      if (!targetUserId) {
        throw new AppError(
          400,
          "INVALID_INPUT",
          `Field 'targetUserId' is required for '${action}'.`,
        );
      }
      if (targetUserId === userId) {
        throw new AppError(
          400,
          "INVALID_INPUT",
          "Moderators cannot mute or remove themselves via room controls.",
        );
      }

      const [{ data: targetUser }, { data: targetMem }] = await Promise.all([
        adminClient
          .from("users")
          .select("platform_role")
          .eq("id", targetUserId)
          .maybeSingle(),
        adminClient
          .from("community_memberships")
          .select("role, status")
          .eq("community_id", room.community_id)
          .eq("user_id", targetUserId)
          .maybeSingle(),
      ]);

      const targetPlatformRole = targetUser?.platform_role;
      const targetIsPlatformAdmin = targetPlatformRole === "platform_admin";
      const targetIsPlatformMod =
        targetPlatformRole === "platform_moderator" || targetIsPlatformAdmin;
      const targetIsCommunityOwner =
        targetMem?.status === "active" && targetMem.role === "owner";

      if (targetIsPlatformAdmin && platformRole !== "platform_admin") {
        throw new AppError(
          403,
          "INSUFFICIENT_ROLE",
          "Only a platform administrator can moderate another administrator.",
        );
      }
      if (targetIsPlatformMod && !isPlatformMod) {
        throw new AppError(
          403,
          "INSUFFICIENT_ROLE",
          "Community hosts cannot moderate platform moderators.",
        );
      }
      if (
        targetIsCommunityOwner &&
        !isPlatformMod &&
        membership?.role !== "owner"
      ) {
        throw new AppError(
          403,
          "INSUFFICIENT_ROLE",
          "Only the community owner or platform moderator can act on the owner.",
        );
      }
    }

    let livekitWarning: string | null = null;

    if (action === "start_room") {
      if (room.status === "ended") {
        throw new AppError(409, "ROOM_ENDED", "Cannot restart an ended room.");
      }
      await adminClient
        .from("rooms")
        .update({ status: "live", started_at: new Date().toISOString() })
        .eq("id", room.id);
    } else if (action === "lock_room") {
      if (room.status === "ended") {
        throw new AppError(409, "ROOM_ENDED", "Cannot lock an ended room.");
      }
      await adminClient
        .from("rooms")
        .update({ is_locked: true, status: "locked" })
        .eq("id", room.id);
    } else if (action === "unlock_room") {
      if (room.status === "ended") {
        throw new AppError(409, "ROOM_ENDED", "Cannot unlock an ended room.");
      }
      const nextStatus = room.status === "scheduled" ? "scheduled" : "live";
      await adminClient
        .from("rooms")
        .update({ is_locked: false, status: nextStatus })
        .eq("id", room.id);
    } else if (action === "mute_participant" && targetUserId) {
      if (room.status === "ended") {
        throw new AppError(409, "ROOM_ENDED", "Room has already ended.");
      }
      try {
        await livekitMuteParticipant(room.livekit_room_name, targetUserId);
      } catch (lkErr) {
        log.warn("livekit_mute_failed", { roomId: room.id, lkErr });
        livekitWarning = "LiveKit track mute failed; participant record updated.";
      }
      await adminClient
        .from("room_participants")
        .update({ is_muted_by_mod: true })
        .eq("room_id", room.id)
        .eq("user_id", targetUserId);
    } else if (action === "remove_participant" && targetUserId) {
      if (room.status === "ended") {
        throw new AppError(409, "ROOM_ENDED", "Room has already ended.");
      }
      try {
        await livekitRemoveParticipant(room.livekit_room_name, targetUserId);
      } catch (lkErr) {
        log.warn("livekit_remove_failed", { roomId: room.id, lkErr });
        livekitWarning = "LiveKit removal returned an error; DB status marked removed.";
      }
      await adminClient
        .from("room_participants")
        .update({ status: "removed", left_at: new Date().toISOString() })
        .eq("room_id", room.id)
        .eq("user_id", targetUserId);
    } else if (action === "end_room") {
      try {
        await livekitDeleteRoom(room.livekit_room_name);
      } catch (lkErr) {
        log.warn("livekit_delete_room_failed", { roomId: room.id, lkErr });
        livekitWarning = "LiveKit room close returned an error; DB room marked ended.";
      }
      const nowIso = new Date().toISOString();
      await adminClient
        .from("rooms")
        .update({ status: "ended", ended_at: nowIso, is_locked: false })
        .eq("id", room.id);
      await adminClient
        .from("room_participants")
        .update({ status: "left", left_at: nowIso })
        .eq("room_id", room.id)
        .eq("status", "joined");
    }

    // Record immutable moderation audit row for sensitive controls
    if (
      ["mute_participant", "remove_participant", "lock_room", "unlock_room", "end_room"].includes(
        action,
      )
    ) {
      await adminClient.from("moderation_actions").insert({
        actor_id: userId,
        action_type: action,
        target_user_id: targetUserId ?? null,
        target_community_id: room.community_id,
        target_room_id: room.id,
        reason: reason || `Room control action: ${action}`,
        metadata: livekitWarning ? { livekitWarning } : {},
      });
    }

    log.info("room_control_executed", { roomId: room.id, action, userId });

    return jsonResponse(
      {
        ok: true,
        action,
        roomId: room.id,
        ...(livekitWarning ? { warning: livekitWarning } : {}),
      },
      200,
      {},
      requestId,
    );
  } catch (err) {
    log.warn("room_control_failed", { err });
    return errorResponse(err, requestId);
  }
}
