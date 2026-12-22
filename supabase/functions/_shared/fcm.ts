/**
 * Firebase Cloud Messaging (FCM) HTTP v1 client using service-account RS256
 * OAuth2 JWT exchange via Web Crypto.
 *
 * Detects UNREGISTERED / invalid tokens so callers can prune stale rows from
 * `public.push_tokens`. Returns clear `FCM_UNCONFIGURED` status when env vars
 * are absent so in-app notification persistence still succeeds honestly.
 */

import { AppError } from "./errors.ts";
import { base64UrlEncode } from "./livekit.ts";

export interface FcmConfig {
  projectId: string;
  clientEmail: string;
  privateKeyPem: string;
}

export interface FcmPushPayload {
  title: string;
  body: string;
  data?: Record<string, string>;
}

export type FcmBatchStatus =
  | "SENT"
  | "PARTIAL"
  | "FAILED"
  | "NO_TOKENS"
  | "FCM_UNCONFIGURED";

export interface FcmBatchResult {
  configured: boolean;
  status: FcmBatchStatus;
  sentCount: number;
  failedCount: number;
  invalidTokens: string[];
}

interface CachedAccessToken {
  cacheKey: string;
  accessToken: string;
  expiresAtMs: number;
}

interface GoogleErrorResponse {
  error?: {
    code?: number;
    status?: string;
    message?: string;
    details?: Array<{
      "@type"?: string;
      errorCode?: string;
    }>;
  };
}

const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
const OAUTH_TOKEN_URL = "https://oauth2.googleapis.com/token";
const HTTP_TIMEOUT_MS = 10_000;
const TOKEN_REFRESH_SKEW_MS = 60_000;

const textEncoder = new TextEncoder();
let cachedToken: CachedAccessToken | null = null;

export function getFcmConfig(): FcmConfig | null {
  const projectId = Deno.env.get("FCM_PROJECT_ID")?.trim() ?? "";
  const clientEmail = Deno.env.get("FCM_CLIENT_EMAIL")?.trim() ?? "";
  const rawKey = Deno.env.get("FCM_PRIVATE_KEY")?.trim() ?? "";

  if (!projectId || !clientEmail || !rawKey) {
    return null;
  }

  // Support single-line escaped PEM secrets from env stores.
  const privateKeyPem = rawKey.replace(/\\n/g, "\n");
  return { projectId, clientEmail, privateKeyPem };
}

export function requireFcmConfig(): FcmConfig {
  const cfg = getFcmConfig();
  if (!cfg) {
    throw new AppError(
      503,
      "FCM_UNCONFIGURED",
      "Push notification service (FCM) is not configured on this server.",
    );
  }
  return cfg;
}

function pemToPkcs8Bytes(pem: string): Uint8Array {
  const cleaned = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  if (!cleaned) {
    throw new AppError(
      503,
      "FCM_UNCONFIGURED",
      "FCM private key format is invalid.",
    );
  }

  const binary = atob(cleaned);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

async function signRs256Jwt(
  payload: Record<string, unknown>,
  privateKeyPem: string,
): Promise<string> {
  const headerB64 = base64UrlEncode(
    textEncoder.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })),
  );
  const payloadB64 = base64UrlEncode(textEncoder.encode(JSON.stringify(payload)));
  const signingInput = `${headerB64}.${payloadB64}`;

  const pkcs8Bytes = pemToPkcs8Bytes(privateKeyPem);
  const cryptoKey = await crypto.subtle.importKey(
    "pkcs8",
    pkcs8Bytes.slice().buffer,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    cryptoKey,
    textEncoder.encode(signingInput).slice().buffer,
  );

  return `${signingInput}.${base64UrlEncode(new Uint8Array(signature))}`;
}

async function getOAuthAccessToken(config: FcmConfig): Promise<string> {
  const cacheKey = `${config.projectId}:${config.clientEmail}`;
  if (
    cachedToken &&
    cachedToken.cacheKey === cacheKey &&
    cachedToken.expiresAtMs - TOKEN_REFRESH_SKEW_MS > Date.now()
  ) {
    return cachedToken.accessToken;
  }

  const nowSec = Math.floor(Date.now() / 1000);
  const assertion = await signRs256Jwt(
    {
      iss: config.clientEmail,
      scope: FCM_SCOPE,
      aud: OAUTH_TOKEN_URL,
      iat: nowSec,
      exp: nowSec + 3600,
    },
    config.privateKeyPem,
  );

  const form = new URLSearchParams({
    grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
    assertion,
  });

  const res = await fetch(OAUTH_TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: form.toString(),
    signal: AbortSignal.timeout(HTTP_TIMEOUT_MS),
  });

  if (!res.ok) {
    throw new AppError(
      502,
      "FCM_ERROR",
      "Failed to obtain Google OAuth2 token for FCM.",
    );
  }

  const tokenData = (await res.json()) as {
    access_token?: unknown;
    expires_in?: unknown;
  };
  if (typeof tokenData.access_token !== "string" || !tokenData.access_token) {
    throw new AppError(502, "FCM_ERROR", "OAuth2 token response was malformed.");
  }

  const expiresInSec =
    typeof tokenData.expires_in === "number" ? tokenData.expires_in : 3600;

  cachedToken = {
    cacheKey,
    accessToken: tokenData.access_token,
    expiresAtMs: Date.now() + expiresInSec * 1000,
  };

  return cachedToken.accessToken;
}

function isInvalidTokenError(status: number, body: GoogleErrorResponse): boolean {
  if (status === 404) return true;
  const err = body.error;
  if (!err) return false;
  if (err.status === "NOT_FOUND" || err.status === "UNREGISTERED") return true;

  const details = Array.isArray(err.details) ? err.details : [];
  for (const detail of details) {
    if (
      detail.errorCode === "UNREGISTERED" ||
      detail.errorCode === "SENDER_ID_MISMATCH"
    ) {
      return true;
    }
  }

  if (
    status === 400 &&
    typeof err.message === "string" &&
    err.message.toLowerCase().includes("registration token")
  ) {
    return true;
  }

  return false;
}

/**
 * Sends a push notification to a list of FCM registration tokens.
 * Never throws on unconfigured env — returns `status: "FCM_UNCONFIGURED"`.
 */
export async function sendFcmPushBatch(
  tokens: string[],
  payload: FcmPushPayload,
): Promise<FcmBatchResult> {
  const config = getFcmConfig();
  if (!config) {
    return {
      configured: false,
      status: "FCM_UNCONFIGURED",
      sentCount: 0,
      failedCount: 0,
      invalidTokens: [],
    };
  }

  const uniqueTokens = Array.from(
    new Set(tokens.map((t) => t.trim()).filter((t) => t.length > 0)),
  );
  if (uniqueTokens.length === 0) {
    return {
      configured: true,
      status: "NO_TOKENS",
      sentCount: 0,
      failedCount: 0,
      invalidTokens: [],
    };
  }

  let accessToken: string;
  try {
    accessToken = await getOAuthAccessToken(config);
  } catch {
    return {
      configured: true,
      status: "FAILED",
      sentCount: 0,
      failedCount: uniqueTokens.length,
      invalidTokens: [],
    };
  }

  const endpoint =
    `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(config.projectId)}/messages:send`;

  const stringData: Record<string, string> = {};
  if (payload.data) {
    for (const [k, v] of Object.entries(payload.data)) {
      stringData[k] = String(v);
    }
  }

  let sentCount = 0;
  let failedCount = 0;
  const invalidTokens: string[] = [];

  for (const token of uniqueTokens) {
    try {
      const res = await fetch(endpoint, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token,
            notification: {
              title: payload.title,
              body: payload.body,
            },
            data: stringData,
            android: {
              priority: "HIGH",
            },
            apns: {
              payload: {
                aps: {
                  sound: "default",
                },
              },
            },
          },
        }),
        signal: AbortSignal.timeout(HTTP_TIMEOUT_MS),
      });

      if (res.ok) {
        sentCount++;
        continue;
      }

      failedCount++;
      let errBody: GoogleErrorResponse = {};
      try {
        errBody = (await res.json()) as GoogleErrorResponse;
      } catch {
        // Non-JSON response
      }

      if (isInvalidTokenError(res.status, errBody)) {
        invalidTokens.push(token);
      }
    } catch {
      failedCount++;
    }
  }

  const status: FcmBatchStatus =
    sentCount === uniqueTokens.length
      ? "SENT"
      : sentCount > 0
      ? "PARTIAL"
      : "FAILED";

  return {
    configured: true,
    status,
    sentCount,
    failedCount,
    invalidTokens,
  };
}
