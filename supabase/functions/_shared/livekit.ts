/**
 * Pure Web Crypto LiveKit HS256 JWT minting and official LiveKit Twirp HTTP
 * RoomService client.
 *
 * Security rule: NEVER returns fake or placeholder tokens when credentials are
 * absent — throws AppError(503, "LIVEKIT_UNCONFIGURED", ...).
 */

import { AppError } from "./errors.ts";

export interface LiveKitConfig {
  url: string;
  httpUrl: string;
  apiKey: string;
  apiSecret: string;
}

export interface LiveKitVideoGrant {
  room?: string;
  roomJoin?: boolean;
  roomCreate?: boolean;
  roomList?: boolean;
  roomAdmin?: boolean;
  canPublish?: boolean;
  canSubscribe?: boolean;
  canPublishData?: boolean;
}

export interface MintLiveKitTokenOptions {
  roomName: string;
  participantIdentity: string;
  participantName?: string;
  metadata?: string;
  canPublish: boolean;
  canSubscribe: boolean;
  canPublishData: boolean;
  roomAdmin?: boolean;
  ttlSeconds?: number;
}

export interface MintedLiveKitToken {
  url: string;
  token: string;
  roomName: string;
  expiresAt: string;
}

const DEFAULT_TOKEN_TTL_SECONDS = 900; // 15 minutes per docs/04-API-SPECIFICATION.md
const MIN_TOKEN_TTL_SECONDS = 60;
const MAX_TOKEN_TTL_SECONDS = 3600;
const TWIRP_TIMEOUT_MS = 10_000;

const textEncoder = new TextEncoder();

export function base64UrlEncode(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function encodeJsonBase64Url(value: unknown): string {
  return base64UrlEncode(textEncoder.encode(JSON.stringify(value)));
}

function toHttpBaseUrl(wsUrl: string): string {
  const parsed = new URL(wsUrl);
  if (parsed.protocol === "wss:") {
    parsed.protocol = "https:";
  } else if (parsed.protocol === "ws:") {
    parsed.protocol = "http:";
  } else if (parsed.protocol !== "https:" && parsed.protocol !== "http:") {
    throw new AppError(
      503,
      "LIVEKIT_UNCONFIGURED",
      "LIVEKIT_URL must use wss:// or ws:// protocol.",
    );
  }
  return parsed.toString().replace(/\/+$/, "");
}

export function isLiveKitConfigured(): boolean {
  const url = Deno.env.get("LIVEKIT_URL")?.trim() ?? "";
  const apiKey = Deno.env.get("LIVEKIT_API_KEY")?.trim() ?? "";
  const apiSecret = Deno.env.get("LIVEKIT_API_SECRET")?.trim() ?? "";
  return Boolean(url && apiKey && apiSecret);
}

export function getLiveKitConfig(): LiveKitConfig {
  const url = Deno.env.get("LIVEKIT_URL")?.trim() ?? "";
  const apiKey = Deno.env.get("LIVEKIT_API_KEY")?.trim() ?? "";
  const apiSecret = Deno.env.get("LIVEKIT_API_SECRET")?.trim() ?? "";

  if (!url || !apiKey || !apiSecret) {
    throw new AppError(
      503,
      "LIVEKIT_UNCONFIGURED",
      "LiveKit video service is not configured on this server.",
    );
  }

  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    throw new AppError(
      503,
      "LIVEKIT_UNCONFIGURED",
      "LiveKit service URL is invalid.",
    );
  }

  if (parsed.protocol !== "wss:" && parsed.protocol !== "ws:") {
    throw new AppError(
      503,
      "LIVEKIT_UNCONFIGURED",
      "LiveKit service URL must use wss:// or ws://.",
    );
  }

  return {
    url: parsed.toString().replace(/\/+$/, ""),
    httpUrl: toHttpBaseUrl(url),
    apiKey,
    apiSecret,
  };
}

async function signHs256Jwt(
  payload: Record<string, unknown>,
  secret: string,
): Promise<string> {
  const headerB64 = encodeJsonBase64Url({ alg: "HS256", typ: "JWT" });
  const payloadB64 = encodeJsonBase64Url(payload);
  const signingInput = `${headerB64}.${payloadB64}`;

  const keyBytes = textEncoder.encode(secret);
  const cryptoKey = await crypto.subtle.importKey(
    "raw",
    keyBytes.slice().buffer,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const signature = await crypto.subtle.sign(
    "HMAC",
    cryptoKey,
    textEncoder.encode(signingInput).slice().buffer,
  );

  return `${signingInput}.${base64UrlEncode(new Uint8Array(signature))}`;
}

export async function mintLiveKitAccessToken(
  opts: MintLiveKitTokenOptions,
  configOverride?: LiveKitConfig,
): Promise<MintedLiveKitToken> {
  const config = configOverride ?? getLiveKitConfig();
  const ttlSeconds = Math.min(
    MAX_TOKEN_TTL_SECONDS,
    Math.max(MIN_TOKEN_TTL_SECONDS, opts.ttlSeconds ?? DEFAULT_TOKEN_TTL_SECONDS),
  );

  const nowSec = Math.floor(Date.now() / 1000);
  const expSec = nowSec + ttlSeconds;

  const grant: LiveKitVideoGrant = {
    room: opts.roomName,
    roomJoin: true,
    canPublish: opts.canPublish,
    canSubscribe: opts.canSubscribe,
    canPublishData: opts.canPublishData,
  };

  if (opts.roomAdmin) {
    grant.roomAdmin = true;
  }

  const payload: Record<string, unknown> = {
    iss: config.apiKey,
    sub: opts.participantIdentity,
    jti: crypto.randomUUID(),
    iat: nowSec,
    nbf: nowSec,
    exp: expSec,
    video: grant,
  };

  if (opts.participantName) {
    payload.name = opts.participantName;
  }
  if (opts.metadata) {
    payload.metadata = opts.metadata;
  }

  const token = await signHs256Jwt(payload, config.apiSecret);
  return {
    url: config.url,
    token,
    roomName: opts.roomName,
    expiresAt: new Date(expSec * 1000).toISOString(),
  };
}

export async function mintLiveKitServerToken(
  roomName?: string,
  ttlSeconds = 120,
  configOverride?: LiveKitConfig,
): Promise<string> {
  const config = configOverride ?? getLiveKitConfig();
  const nowSec = Math.floor(Date.now() / 1000);
  const grant: LiveKitVideoGrant = {
    roomAdmin: true,
    roomList: true,
    roomCreate: true,
    ...(roomName ? { room: roomName } : {}),
  };

  return await signHs256Jwt(
    {
      iss: config.apiKey,
      jti: crypto.randomUUID(),
      iat: nowSec,
      nbf: nowSec,
      exp: nowSec + ttlSeconds,
      video: grant,
    },
    config.apiSecret,
  );
}

export interface LiveKitTrackInfo {
  sid: string;
  type?: string | number;
  name?: string;
  muted?: boolean;
}

export interface LiveKitParticipantInfo {
  sid?: string;
  identity: string;
  name?: string;
  tracks?: LiveKitTrackInfo[];
}

export class LiveKitTwirpError extends Error {
  public readonly status: number;
  public readonly twirpCode: string;

  constructor(status: number, twirpCode: string, message: string) {
    super(message);
    this.name = "LiveKitTwirpError";
    this.status = status;
    this.twirpCode = twirpCode;
  }

  public get isNotFound(): boolean {
    return this.status === 404 || this.twirpCode === "not_found";
  }
}

export class LiveKitRoomServiceClient {
  private readonly config: LiveKitConfig;

  constructor(config?: LiveKitConfig) {
    this.config = config ?? getLiveKitConfig();
  }

  private async call<TResponse>(
    method: string,
    body: Record<string, unknown>,
    roomName?: string,
  ): Promise<TResponse> {
    const serverToken = await mintLiveKitServerToken(roomName, 120, this.config);
    const endpoint = `${this.config.httpUrl}/twirp/livekit.RoomService/${method}`;

    let res: Response;
    try {
      res = await fetch(endpoint, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${serverToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(TWIRP_TIMEOUT_MS),
      });
    } catch {
      throw new AppError(
        502,
        "LIVEKIT_ERROR",
        "Failed to reach LiveKit RoomService API.",
      );
    }

    if (!res.ok) {
      let twirpCode = "unknown";
      let msg = `LiveKit RoomService ${method} failed with status ${res.status}.`;
      try {
        const errJson = (await res.json()) as { code?: unknown; msg?: unknown };
        if (typeof errJson.code === "string") twirpCode = errJson.code;
        if (typeof errJson.msg === "string") msg = errJson.msg;
      } catch {
        // Non-JSON upstream error body
      }
      throw new LiveKitTwirpError(res.status, twirpCode, msg);
    }

    const text = await res.text();
    if (!text) return {} as TResponse;
    return JSON.parse(text) as TResponse;
  }

  public async listParticipants(
    roomName: string,
  ): Promise<LiveKitParticipantInfo[]> {
    const res = await this.call<{ participants?: LiveKitParticipantInfo[] }>(
      "ListParticipants",
      { room: roomName },
      roomName,
    );
    return Array.isArray(res.participants) ? res.participants : [];
  }

  public async mutePublishedTrack(
    roomName: string,
    identity: string,
    trackSid: string,
    muted: boolean,
  ): Promise<void> {
    await this.call(
      "MutePublishedTrack",
      {
        room: roomName,
        identity,
        track_sid: trackSid,
        muted,
      },
      roomName,
    );
  }

  /**
   * Finds all published audio tracks for a participant and mutes them.
   * Returns the number of audio tracks muted.
   */
  public async muteParticipantAudio(
    roomName: string,
    identity: string,
    muted = true,
  ): Promise<number> {
    const participants = await this.listParticipants(roomName);
    const target = participants.find((p) => p.identity === identity);
    if (!target) {
      throw new LiveKitTwirpError(404, "not_found", "Participant not found in room.");
    }

    const audioTracks = (target.tracks ?? []).filter(
      (t) =>
        t.sid &&
        (t.type === "AUDIO" || t.type === 0 || t.type === undefined),
    );

    let count = 0;
    for (const track of audioTracks) {
      await this.mutePublishedTrack(roomName, identity, track.sid, muted);
      count++;
    }
    return count;
  }

  public async removeParticipant(
    roomName: string,
    identity: string,
  ): Promise<void> {
    await this.call(
      "RemoveParticipant",
      {
        room: roomName,
        identity,
      },
      roomName,
    );
  }

  public async deleteRoom(roomName: string): Promise<void> {
    await this.call(
      "DeleteRoom",
      {
        room: roomName,
      },
      roomName,
    );
  }
}
