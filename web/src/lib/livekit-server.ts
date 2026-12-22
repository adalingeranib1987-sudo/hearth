import { AccessToken, RoomServiceClient, TrackSource } from "livekit-server-sdk";
import { getServerLiveKitConfig } from "./env";
import { AppError } from "./errors";
import type { RoomParticipantRole } from "./types";

const TOKEN_TTL_SECONDS = 15 * 60; // 15 minutes short-lived grant

export interface MintLiveKitTokenInput {
  roomName: string;
  participantIdentity: string;
  participantName: string;
  role: RoomParticipantRole;
  canPublish: boolean;
}

export interface MintedLiveKitToken {
  url: string;
  token: string;
  expiresAt: string;
}

export function assertLiveKitConfigured(): {
  url: string;
  apiKey: string;
  apiSecret: string;
} {
  const cfg = getServerLiveKitConfig();
  if (
    !cfg.url ||
    !cfg.apiKey ||
    !cfg.apiSecret ||
    cfg.url.includes("YOUR_") ||
    cfg.apiKey.includes("YOUR_") ||
    cfg.apiSecret.includes("YOUR_")
  ) {
    throw new AppError(
      503,
      "LIVEKIT_UNCONFIGURED",
      "LiveKit video infrastructure is not configured on this server. Set LIVEKIT_URL, LIVEKIT_API_KEY, and LIVEKIT_API_SECRET.",
    );
  }
  return cfg;
}

/**
 * Mints a short-lived LiveKit AccessToken JWT strictly on the server.
 */
export async function mintLiveKitToken(
  input: MintLiveKitTokenInput,
  overrideConfig?: { url: string; apiKey: string; apiSecret: string },
): Promise<MintedLiveKitToken> {
  const cfg = overrideConfig ?? assertLiveKitConfigured();
  const isMod = input.role === "host" || input.role === "moderator";

  const at = new AccessToken(cfg.apiKey, cfg.apiSecret, {
    identity: input.participantIdentity,
    name: input.participantName,
    ttl: TOKEN_TTL_SECONDS,
    metadata: JSON.stringify({ role: input.role }),
  });

  at.addGrant({
    room: input.roomName,
    roomJoin: true,
    canSubscribe: true,
    canPublish: input.canPublish,
    canPublishData: true,
    canPublishSources: input.canPublish
      ? [TrackSource.CAMERA, TrackSource.MICROPHONE, TrackSource.SCREEN_SHARE]
      : [],
    roomAdmin: isMod,
  });

  const token = await at.toJwt();
  const expiresAt = new Date(Date.now() + TOKEN_TTL_SECONDS * 1000).toISOString();

  return {
    url: cfg.url,
    token,
    expiresAt,
  };
}

function getHttpLiveKitUrl(wsUrl: string): string {
  if (wsUrl.startsWith("wss://")) return `https://${wsUrl.slice("wss://".length)}`;
  if (wsUrl.startsWith("ws://")) return `http://${wsUrl.slice("ws://".length)}`;
  return wsUrl;
}

export function createRoomServiceClient(): RoomServiceClient {
  const cfg = assertLiveKitConfigured();
  return new RoomServiceClient(getHttpLiveKitUrl(cfg.url), cfg.apiKey, cfg.apiSecret);
}

/**
 * Best-effort mute of all published audio tracks for a participant.
 */
export async function livekitMuteParticipant(
  roomName: string,
  participantIdentity: string,
): Promise<void> {
  const svc = createRoomServiceClient();
  const participant = await svc.getParticipant(roomName, participantIdentity);
  const audioTracks = participant.tracks.filter(
    (t) => t.source === TrackSource.MICROPHONE,
  );
  await Promise.all(
    audioTracks.map((track) =>
      svc.mutePublishedTrack(roomName, participantIdentity, track.sid, true),
    ),
  );
}

export async function livekitRemoveParticipant(
  roomName: string,
  participantIdentity: string,
): Promise<void> {
  const svc = createRoomServiceClient();
  await svc.removeParticipant(roomName, participantIdentity);
}

export async function livekitDeleteRoom(roomName: string): Promise<void> {
  const svc = createRoomServiceClient();
  await svc.deleteRoom(roomName);
}
