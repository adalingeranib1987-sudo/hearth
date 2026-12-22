import { authenticateApiRequest, enforceRateLimit } from "@/lib/auth-guards";
import { AppError, errorResponse, getRequestId, jsonResponse } from "@/lib/errors";
import { assertLiveKitConfigured, mintLiveKitToken } from "@/lib/livekit-server";
import { createLogger } from "@/lib/logger";
import { isPlatformModeratorRole, parseJsonBody, verifyRequestOrigin } from "@/lib/security";
import type { LiveKitTokenResponse, RoomParticipantRole } from "@/lib/types";
import { livekitTokenRequestSchema } from "@/lib/validation";

export const dynamic = "force-dynamic";

export async function POST(req: Request): Promise<Response> {
  const requestId = getRequestId(req);
  const log = createLogger("/api/livekit/token", requestId);

  try {
    verifyRequestOrigin(req);

    const body = await parseJsonBody(req);
    const parsed = livekitTokenRequestSchema.safeParse(body);
    if (!parsed.success) {
      throw new AppError(
        400,
        "INVALID_INPUT",
        parsed.error.issues[0]?.message || "Invalid roomId.",
      );
    }

    const { roomId } = parsed.data;
    const ctx = await authenticateApiRequest(req);
    const { adminClient, userId, platformRole, displayName } = ctx;

    // Rate limit: 20 token requests / 60s per user
    await enforceRateLimit(adminClient, `livekit_token:${userId}`, 20, 60);

    // Check LiveKit server credentials before mutating participant state
    assertLiveKitConfigured();

    // Load room
    const { data: room, error: roomErr } = await adminClient
      .from("rooms")
      .select(
        "id, community_id, host_id, title, livekit_room_name, status, is_locked, max_participants",
      )
      .eq("id", roomId)
      .maybeSingle();

    if (roomErr || !room) {
      throw new AppError(404, "ROOM_NOT_FOUND", "Video room not found.");
    }

    if (room.status === "ended") {
      throw new AppError(409, "ROOM_ENDED", "This video room has already ended.");
    }

    // Check platform guidelines acknowledgement
    const { data: currentGuidelines } = await adminClient
      .from("guidelines_documents")
      .select("version")
      .eq("is_current", true)
      .maybeSingle();

    if (
      currentGuidelines &&
      ctx.guidelinesAcceptedVersion !== currentGuidelines.version
    ) {
      throw new AppError(
        403,
        "GUIDELINES_REQUIRED",
        "You must accept the current platform community guidelines before joining a room.",
      );
    }

    // Load community membership
    const { data: membership } = await adminClient
      .from("community_memberships")
      .select("role, status")
      .eq("community_id", room.community_id)
      .eq("user_id", userId)
      .maybeSingle();

    const isPlatformMod = isPlatformModeratorRole(platformRole);
    const isActiveMember = membership && membership.status === "active";

    if (!isPlatformMod && !isActiveMember) {
      if (membership?.status === "banned") {
        throw new AppError(
          403,
          "NOT_COMMUNITY_MEMBER",
          "You are banned from this community and cannot join its rooms.",
        );
      }
      throw new AppError(
        403,
        "NOT_COMMUNITY_MEMBER",
        "Active community membership is required to join this room.",
      );
    }

    const isCommunityMod =
      membership?.status === "active" &&
      (membership.role === "owner" || membership.role === "moderator");
    const isHost = room.host_id === userId;
    const isModerator = isHost || isCommunityMod || isPlatformMod;

    // Room status check (scheduled rooms auto-start only for host/mod)
    if (room.status === "scheduled") {
      if (!isModerator) {
        throw new AppError(
          409,
          "ROOM_NOT_LIVE",
          "This room has not started yet. Wait for the host or moderator to open it.",
        );
      }
      await adminClient
        .from("rooms")
        .update({ status: "live", started_at: new Date().toISOString() })
        .eq("id", room.id);
    }

    // Check parent community archive status
    const { data: community } = await adminClient
      .from("communities")
      .select("is_archived")
      .eq("id", room.community_id)
      .maybeSingle();

    if (community?.is_archived && !isPlatformMod) {
      throw new AppError(
        403,
        "FORBIDDEN",
        "This community has been archived and its rooms are closed.",
      );
    }

    // Lock check
    if ((room.is_locked || room.status === "locked") && !isModerator) {
      throw new AppError(
        403,
        "ROOM_LOCKED",
        "This room is currently locked by a host or moderator.",
      );
    }

    // Check host block relationship (hard block if host blocked user or vice versa for non-mods)
    if (!isModerator && room.host_id !== userId) {
      const { data: hostBlock } = await adminClient
        .rpc("is_blocked", { a: userId, b: room.host_id });
      if (hostBlock === true) {
        throw new AppError(
          403,
          "USER_BLOCKED",
          "You cannot join this room due to a privacy block with the host.",
        );
      }
    }

    // Check capacity (mods exempt) and preserve prior mute/removal state
    const [{ data: activeParticipants }, { data: priorSelf }] = await Promise.all([
      adminClient
        .from("room_participants")
        .select("user_id")
        .eq("room_id", room.id)
        .eq("status", "joined")
        .is("left_at", null),
      adminClient
        .from("room_participants")
        .select("status, is_muted_by_mod")
        .eq("room_id", room.id)
        .eq("user_id", userId)
        .maybeSingle(),
    ]);

    if (priorSelf?.status === "removed" && !isModerator) {
      throw new AppError(
        403,
        "FORBIDDEN",
        "You were removed from this room by a moderator and cannot rejoin.",
      );
    }

    const participantIds = (activeParticipants || []).map((p) => p.user_id as string);
    const alreadyJoined = participantIds.includes(userId);
    if (
      !isModerator &&
      !alreadyJoined &&
      participantIds.length >= room.max_participants
    ) {
      throw new AppError(
        409,
        "ROOM_FULL",
        "This room has reached its maximum participant capacity.",
      );
    }

    // Check for blocked co-members (returns warning metadata so client displays consent banner)
    const blockedWarnings: LiveKitTokenResponse["blockedParticipantWarnings"] = [];
    const otherIds = participantIds.filter((id) => id !== userId);
    if (otherIds.length > 0) {
      const { data: blocks } = await adminClient
        .from("blocks")
        .select("blocker_id, blocked_id")
        .or(
          `and(blocker_id.eq.${userId},blocked_id.in.(${otherIds.join(",")})),and(blocked_id.eq.${userId},blocker_id.in.(${otherIds.join(",")}))`,
        );

      const warnedIds = new Set<string>();
      for (const b of blocks || []) {
        const other = b.blocker_id === userId ? b.blocked_id : b.blocker_id;
        if (!warnedIds.has(other)) {
          warnedIds.add(other);
          blockedWarnings.push({
            participantId: other,
            message:
              "A member you have a privacy block with is currently in this room.",
          });
        }
      }
    }

    const roomRole: RoomParticipantRole = isHost
      ? "host"
      : isCommunityMod || isPlatformMod
        ? "moderator"
        : "speaker";

    const isMutedByMod = priorSelf?.is_muted_by_mod === true && !isModerator;
    const canPublish = !isMutedByMod;

    // Upsert room_participants tracking row
    await adminClient.from("room_participants").upsert(
      {
        room_id: room.id,
        user_id: userId,
        role: roomRole,
        status: "joined",
        is_muted_by_mod: isMutedByMod,
        left_at: null,
        joined_at: new Date().toISOString(),
      },
      { onConflict: "room_id,user_id" },
    );

    const minted = await mintLiveKitToken({
      roomName: room.livekit_room_name,
      participantIdentity: userId,
      participantName: displayName,
      role: roomRole,
      canPublish,
    });

    log.info("livekit_token_issued", {
      roomId: room.id,
      userId,
      role: roomRole,
      canPublish,
      blockedWarningCount: blockedWarnings.length,
    });

    const responsePayload: LiveKitTokenResponse = {
      url: minted.url,
      token: minted.token,
      roomName: room.livekit_room_name,
      participantIdentity: userId,
      role: roomRole,
      canPublish,
      expiresAt: minted.expiresAt,
      blockedParticipantWarnings: blockedWarnings,
    };

    return jsonResponse(responsePayload, 200, {}, requestId);
  } catch (err) {
    log.warn("livekit_token_denied", { err });
    return errorResponse(err, requestId);
  }
}
