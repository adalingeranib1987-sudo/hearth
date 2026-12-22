/**
 * Privacy-aware structured JSON logger.
 * Automatically redacts sensitive keys (tokens, secrets, passwords, emails,
 * private keys, message bodies, etc.) and scrubs sensitive token/email
 * patterns from free-text values.
 */

export type LogLevel = "debug" | "info" | "warn" | "error";

const REDACTED = "[REDACTED]";
const MAX_DEPTH = 5;
const MAX_STRING_LEN = 500;

const SENSITIVE_KEY_EXACT = new Set([
  "authorization",
  "cookie",
  "set-cookie",
  "apikey",
  "api_key",
  "x-api-key",
  "token",
  "access_token",
  "refresh_token",
  "id_token",
  "fcm_token",
  "push_token",
  "livekit_token",
  "server_token",
  "secret",
  "api_secret",
  "client_secret",
  "livekit_api_secret",
  "password",
  "passwd",
  "email",
  "client_email",
  "fcm_client_email",
  "private_key",
  "fcm_private_key",
  "service_role",
  "service_role_key",
  "supabase_service_role_key",
  "signature",
  "body",
  "message",
  "details",
  "reason",
  "resolution_note",
  "bio",
  "jwt",
  "bearer",
  "credentials",
  "confirmation",
  "phone",
  "ip",
  "ip_address",
  "x-forwarded-for",
  "x-real-ip",
]);

const SENSITIVE_KEY_SUBSTRINGS = [
  "token",
  "secret",
  "password",
  "private_key",
  "authorization",
  "cookie",
  "email",
  "credential",
  "service_role",
];

const JWT_PATTERN = /eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}/g;
const BEARER_PATTERN = /Bearer\s+[A-Za-z0-9._~+/-]+=*/gi;
const EMAIL_PATTERN = /[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/g;
const PEM_PATTERN = /-----BEGIN [A-Z ]+-----[\s\S]*?-----END [A-Z ]+-----/g;

function isSensitiveKey(key: string): boolean {
  const lower = key.toLowerCase();
  if (SENSITIVE_KEY_EXACT.has(lower)) return true;
  return SENSITIVE_KEY_SUBSTRINGS.some((sub) => lower.includes(sub));
}

function scrubString(value: string): string {
  let scrubbed = value
    .replace(PEM_PATTERN, REDACTED)
    .replace(BEARER_PATTERN, `Bearer ${REDACTED}`)
    .replace(JWT_PATTERN, REDACTED)
    .replace(EMAIL_PATTERN, "[REDACTED_EMAIL]");
  if (scrubbed.length > MAX_STRING_LEN) {
    scrubbed = `${scrubbed.slice(0, MAX_STRING_LEN)}...[TRUNCATED]`;
  }
  return scrubbed;
}

export function sanitizeForLog(
  value: unknown,
  depth = 0,
  seen: WeakSet<object> = new WeakSet(),
): unknown {
  if (value === null || value === undefined) return value;
  if (typeof value === "string") return scrubString(value);
  if (typeof value === "number" || typeof value === "boolean") return value;
  if (typeof value === "bigint") return value.toString();

  if (depth >= MAX_DEPTH) return "[MAX_DEPTH]";

  if (value instanceof Error) {
    const out: Record<string, unknown> = {
      name: value.name,
      errorMessage: scrubString(value.message),
    };
    const maybeCode = (value as { code?: unknown }).code;
    if (typeof maybeCode === "string") {
      out.code = maybeCode;
    }
    const maybeStatus = (value as { status?: unknown }).status;
    if (typeof maybeStatus === "number") {
      out.status = maybeStatus;
    }
    return out;
  }

  if (typeof value === "object") {
    if (seen.has(value)) return "[CIRCULAR]";
    seen.add(value);

    if (Array.isArray(value)) {
      return value.slice(0, 50).map((item) => sanitizeForLog(item, depth + 1, seen));
    }

    const result: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
      if (isSensitiveKey(k)) {
        result[k] = REDACTED;
      } else {
        result[k] = sanitizeForLog(v, depth + 1, seen);
      }
    }
    return result;
  }

  return String(value);
}

export interface Logger {
  debug(event: string, meta?: Record<string, unknown>): void;
  info(event: string, meta?: Record<string, unknown>): void;
  warn(event: string, meta?: Record<string, unknown>): void;
  error(event: string, meta?: Record<string, unknown>): void;
}

export function createLogger(fn: string, requestId: string): Logger {
  const emit = (
    level: LogLevel,
    event: string,
    meta?: Record<string, unknown>,
  ): void => {
    const entry: Record<string, unknown> = {
      timestamp: new Date().toISOString(),
      level,
      fn,
      requestId,
      event: scrubString(event),
    };
    if (meta && Object.keys(meta).length > 0) {
      entry.meta = sanitizeForLog(meta);
    }
    const line = JSON.stringify(entry);
    if (level === "error") {
      console.error(line);
    } else if (level === "warn") {
      console.warn(line);
    } else {
      console.log(line);
    }
  };

  return {
    debug: (event, meta) => emit("debug", event, meta),
    info: (event, meta) => emit("info", event, meta),
    warn: (event, meta) => emit("warn", event, meta),
    error: (event, meta) => emit("error", event, meta),
  };
}
