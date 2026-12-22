/**
 * Edge Function: livekit-token
 * POST /functions/v1/livekit-token
 *
 * Authorizes room entry and mints a short-lived LiveKit JWT (15m TTL).
 * Strictly enforces: JWT auth, active/non-suspended status, rate limit,
 * community membership, guidelines acceptance, room status/lock/capacity,
 * and bidirectional block rules. Never returns fake/placeholder tokens.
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
  getLiveKitConfig,
  mintLiveKitAccessToken,
} from "../_shared/livekit.ts";
import { createLogger } from "../_shared/logger.ts";
import { enforceRateLimit } from "../_shared/rateLimit.ts";
import { assertUuidV4, parseJsonBody } from "../_shared/validation.ts";

interface BlockedWarning {
  participantId: string;
  reason: "blocked_relationship";
}

function buildLiveKitRoomName(roomId: string, storedName: string | null): string {
  const candidate = storedName?.trim();
  return candidate && candidate.length > 0 ? candidate : `hearth-${roomId}`;
}

Deno.serve(async (req: Request): Promise<Response> => {
  const requestId = getRequestId(req);
  const cors = resolveCors(req);
  const log = createLogger("livekit-token", requestId);

  const preflight = handlePreflight(req, cors, requestId);
  if (preflight) return preflight;

  try {
    assertCorsAllowed(cors);
    assertMethod(req, "POST");

    const serviceClient = getServiceClient();
    const auth = await requireAuth(req, serviceClient);

    const rate = await enforceRateLimit(serviceClient, {
      key: `livekit_token:${auth.userId}`,
      maxHits: 20,
      windowSeconds: 60,
    });

    const body = await parseJsonBody(req, 4096);
    const roomId = assertUuidV4(body.roomId, "roomId");

    // Verify LiveKit credentials BEFORE mutating room or participant rows.
    const liveKitConfig = getLiveKitConfig();

    const { data: room, error: roomErr } = await serviceClient
      .from("rooms")
      .select(
        "id, community_id, host_id, title, livekit_room_name, status, is_locked, max_participants",
      )
      .eq("id", roomId)
      .maybeSingle();

    if (roomErr) {
      log.error("room_lookup_failed", { roomId, error: roomErr.message });
      throw new AppError(500, "INTERNAL_ERROR", "Unable to load room details.");
    }
    if (!room) {
      throw new AppError(404, "ROOM_NOT_FOUND", "Video room was not found.");
    }

    const { data: community, error: commErr } = await serviceClient
      .from("communities")
      .select("id, is_archived")
      .eq("id", room.community_id)
      .maybeSingle();

    if (commErr || !community) {
      throw new AppError(404, "NOT_FOUND", "Parent community was not found.");
    }

    const isPlatformMod = isPlatformModeratorRole(auth.platformRole);

    if (community.is_archived && !isPlatformMod) {
      throw new AppError(
        403,
        "FORBIDDEN",
        "This community has been archived and its rooms are closed.",
      );
    }

    // Load caller's community membership
    const { data: membership, error: memberErr } = await serviceClient
      .from("community_memberships")
      .select("role, status, guidelines_accepted_version")
      .eq("community_id", room.community_id)
      .eq("user_id", auth.userId)
      .maybeSingle();

    if (memberErr) {
      log.error("membership_lookup_failed", {
        roomId,
        communityId: room.community_id,
        error: memberErr.message,
      });
      throw new AppError(
        500,
        "INTERNAL_ERROR",
        "Unable to verify community membership.",
      );
    }

    const isActiveMember = membership?.status === "active";
    if (!isActiveMember && !isPlatformMod) {
      throw new AppError(
        403,
        "NOT_COMMUNITY_MEMBER",
        "Active community membership is required to join this room.",
      );
    }

    const isHost = room.host_id === auth.userId;
    const isCommunityMod =
      isActiveMember &&
      (membership.role === "owner" || membership.role === "moderator");
    const isPrivileged = isPlatformMod || isHost || isCommunityMod;

    // Room lifecycle checks
    if (room.status === "ended") {
      throw new AppError(409, "ROOM_ENDED", "This video room has already ended.");
    }

    if (room.status === "scheduled") {
      if (!isPrivileged) {
        throw new AppError(
          409,
          "ROOM_NOT_LIVE",
          "This room has not started yet.",
        );
      }
      const { error: startErr } = await serviceClient
        .from("rooms")
        .update({
          status: "live",
          started_at: new Date().toISOString(),
        })
        .eq("id", roomId);

      if (startErr) {
        log.error("room_auto_start_failed", { roomId, error: startErr.message });
        throw new AppError(500, "INTERNAL_ERROR", "Unable to start room.");
      }
    }

    if ((room.is_locked || room.status === "locked") && !isPrivileged) {
      throw new AppError(
        403,
        "ROOM_LOCKED",
        "This room is currently locked by a host or moderator.",
      );
    }

    // Guidelines acceptance check (must match current platform guidelines version)
    const { data: profile, error: profileErr } = await serviceClient
      .from("profiles")
      .select("display_name, guidelines_accepted_version")
      .eq("user_id", auth.userId)
      .maybeSingle();

    if (profileErr) {
      log.error("profile_lookup_failed", { userId: auth.userId });
      throw new AppError(500, "INTERNAL_ERROR", "Unable to load profile.");
    }

    if (!isPlatformMod) {
      const { data: currentGuideline, error: guideErr } = await serviceClient
        .from("guidelines_documents")
        .select("version")
        .eq("is_current", true)
        .maybeSingle();

      if (guideErr) {
        log.error("guidelines_lookup_failed", { error: guideErr.message });
        throw new AppError(
          500,
          "INTERNAL_ERROR",
          "Unable to verify community guidelines acceptance.",
        );
      }

      if (
        currentGuideline &&
        profile?.guidelines_accepted_version !== currentGuideline.version
      ) {
        throw new AppError(
          403,
          "GUIDELINES_REQUIRED",
          "You must accept the latest community guidelines before joining a room.",
        );
      }
    }

    // Bidirectional block check with host
    if (room.host_id !== auth.userId && !isPlatformMod) {
      const { data: hostBlockRows, error: hostBlockErr } = await serviceClient
        .from("blocks")
        .select("blocker_id, blocked_id")
        .or(
          `and(blocker_id.eq.${auth.userId},blocked_id.eq.${room.host_id}),and(blocker_id.eq.${room.host_id},blocked_id.eq.${auth.userId})`,
        )
        .limit(1);

      if (hostBlockErr) {
        log.error("block_check_failed", { roomId, error: hostBlockErr.message });
        throw new AppError(500, "INTERNAL_ERROR", "Unable to verify safety rules.");
      }

      if (hostBlockRows && hostBlockRows.length > 0) {
        throw new AppError(
          403,
          "USER_BLOCKED",
          "You cannot join this room due to an active block with the room host.",
        );
      }
    }

    // Fetch active participants for capacity & non-host block warning metadata
    const [{ data: activeParticipants, error: partErr }, { data: priorSelf }] =
      await Promise.all([
        serviceClient
          .from("room_participants")
          .select("user_id, is_muted_by_mod")
          .eq("room_id", roomId)
          .is("left_at", null),
        serviceClient
          .from("room_participants")
          .select("status, is_muted_by_mod")
          .eq("room_id", roomId)
          .eq("user_id", auth.userId)
          .maybeSingle(),
      ]);

    if (partErr) {
      log.error("participants_lookup_failed", { roomId, error: partErr.message });
      throw new AppError(
        500,
        "INTERNAL_ERROR",
        "Unable to inspect current room participants.",
      );
    }

    if (priorSelf?.status === "removed" && !isPrivileged) {
      throw new AppError(
        403,
        "FORBIDDEN",
        "You were removed from this room by a moderator and cannot rejoin.",
      );
    }

    const participants = activeParticipants ?? [];
    const existingSelf = participants.find((p) => p.user_id === auth.userId) ??
      (priorSelf ? { user_id: auth.userId, is_muted_by_mod: priorSelf.is_muted_by_mod } : undefined);
    const otherUserIds = participants
      .map((p) => p.user_id as string)
      .filter((uid) => uid !== auth.userId);

    const maxParticipants =
      typeof room.max_participants === "number" && room.max_participants > 0
        ? room.max_participants
        : 16;

    if (!isPrivileged && !existingSelf && otherUserIds.length >= maxParticipants) {
      throw new AppError(
        409,
        "ROOM_FULL",
        "This room has reached its participant limit.",
      );
    }

    // Build non-directional block warnings for co-participants without revealing blocker identity
    const blockedParticipantWarnings: BlockedWarning[] = [];
    if (otherUserIds.length > 0) {
      const { data: coBlocks, error: coBlockErr } = await serviceClient
        .from("blocks")
        .select("blocker_id, blocked_id")
        .or(`blocker_id.eq.${auth.userId},blocked_id.eq.${auth.userId}`);

      if (!coBlockErr && coBlocks && coBlocks.length > 0) {
        const blockedSet = new Set<string>();
        for (const row of coBlocks) {
          if (row.blocker_id === auth.userId) blockedSet.add(row.blocked_id as string);
          if (row.blocked_id === auth.userId) blockedSet.add(row.blocker_id as string);
        }
        for (const otherId of otherUserIds) {
          if (blockedSet.has(otherId)) {
            blockedParticipantWarnings.push({
              participantId: otherId,
              reason: "blocked_relationship",
            });
          }
        }
      }
    }

    const participantRole: "host" | "moderator" | "speaker" = isHost
      ? "host"
      : isPlatformMod || isCommunityMod
      ? "moderator"
      : "speaker";

    const canPublish = isPrivileged
      ? true
      : !(existingSelf?.is_muted_by_mod === true);

    const roomName = buildLiveKitRoomName(
      room.id as string,
      (room.livekit_room_name as string | null) ?? null,
    );

    const minted = await mintLiveKitAccessToken(
      {
        roomName,
        participantIdentity: auth.userId,
        participantName:
          typeof profile?.display_name === "string" && profile.display_name.trim()
            ? profile.display_name.trim().slice(0, 80)
            : undefined,
        canPublish,
        canSubscribe: true,
        canPublishData: true,
        roomAdmin: isPrivileged,
        metadata: JSON.stringify({
          role: participantRole,
          communityId: room.community_id,
        }),
        ttlSeconds: 900,
      },
      liveKitConfig,
    );

    const nowIso = new Date().toISOString();
    const { error: upsertErr } = await serviceClient
      .from("room_participants")
      .upsert(
        {
          room_id: roomId,
          user_id: auth.userId,
          role: participantRole,
          status: "joined",
          is_muted_by_mod: existingSelf?.is_muted_by_mod === true && !isPrivileged,
          joined_at: nowIso,
          left_at: null,
        },
        { onConflict: "room_id,user_id" },
      );

    if (upsertErr) {
      log.error("participant_upsert_failed", {
        roomId,
        userId: auth.userId,
        error: upsertErr.message,
      });
      throw new AppError(
        500,
        "INTERNAL_ERROR",
        "Unable to record room participation.",
      );
    }

    log.info("livekit_token_issued", {
      roomId,
      communityId: room.community_id,
      userId: auth.userId,
      role: participantRole,
      canPublish,
      warningCount: blockedParticipantWarnings.length,
    });

    return jsonResponse(
      {
        url: minted.url,
        token: minted.token,
        roomName: minted.roomName,
        participantIdentity: auth.userId,
        role: participantRole,
        canPublish,
        expiresAt: minted.expiresAt,
        blockedParticipantWarnings,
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
