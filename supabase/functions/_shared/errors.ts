/**
 * Typed application error handling and consistent JSON response envelope
 * aligned with docs/04-API-SPECIFICATION.md.
 */

export type ErrorCode =
  | "INVALID_INPUT"
  | "INVALID_JSON"
  | "UNSUPPORTED_MEDIA_TYPE"
  | "PAYLOAD_TOO_LARGE"
  | "METHOD_NOT_ALLOWED"
  | "UNAUTHORIZED"
  | "CORS_ORIGIN_DENIED"
  | "FORBIDDEN"
  | "ACCOUNT_SUSPENDED"
  | "ACCOUNT_DELETED"
  | "GUIDELINES_REQUIRED"
  | "NOT_COMMUNITY_MEMBER"
  | "FORBIDDEN_NOT_MEMBER"
  | "USER_BLOCKED"
  | "ROOM_LOCKED"
  | "ROLE_HIERARCHY_DENIED"
  | "INSUFFICIENT_ROLE"
  | "NOT_FOUND"
  | "ROOM_NOT_FOUND"
  | "ROOM_ENDED"
  | "ROOM_FULL"
  | "ROOM_NOT_LIVE"
  | "CONFLICT"
  | "RATE_LIMITED"
  | "INTERNAL_ERROR"
  | "SERVER_MISCONFIGURED"
  | "LIVEKIT_UNCONFIGURED"
  | "LIVEKIT_ERROR"
  | "FCM_UNCONFIGURED"
  | "FCM_ERROR"
  | "RATE_LIMIT_UNAVAILABLE";

export interface ErrorEnvelope {
  error: {
    code: ErrorCode;
    message: string;
    requestId: string;
  };
}

export class AppError extends Error {
  public readonly status: number;
  public readonly code: ErrorCode;
  public readonly headers: Record<string, string>;

  constructor(
    status: number,
    code: ErrorCode,
    message: string,
    headers: Record<string, string> = {},
  ) {
    super(message);
    this.name = "AppError";
    this.status = status;
    this.code = code;
    this.headers = headers;
  }
}

const REQUEST_ID_PATTERN = /^[A-Za-z0-9._-]{8,64}$/;

/**
 * Accepts a safe caller-supplied X-Request-Id or generates a fresh request ID.
 */
export function getRequestId(req: Request): string {
  const incoming = req.headers.get("x-request-id")?.trim();
  if (incoming && REQUEST_ID_PATTERN.test(incoming)) {
    return incoming;
  }
  return `req_${crypto.randomUUID()}`;
}

function mergeSecurityHeaders(
  base: Record<string, string> = {},
  extra: Record<string, string> = {},
): Headers {
  const headers = new Headers();
  headers.set("Content-Type", "application/json; charset=utf-8");
  headers.set("Cache-Control", "no-store");
  headers.set("X-Content-Type-Options", "nosniff");
  headers.set("Referrer-Policy", "no-referrer");
  for (const [k, v] of Object.entries(base)) {
    headers.set(k, v);
  }
  for (const [k, v] of Object.entries(extra)) {
    headers.set(k, v);
  }
  return headers;
}

export function jsonResponse(
  body: unknown,
  status = 200,
  headers: Record<string, string> = {},
  requestId?: string,
): Response {
  const extra: Record<string, string> = requestId
    ? { "X-Request-Id": requestId }
    : {};
  return new Response(JSON.stringify(body), {
    status,
    headers: mergeSecurityHeaders(headers, extra),
  });
}

export function errorResponse(
  err: unknown,
  requestId: string,
  corsHeaders: Record<string, string> = {},
): Response {
  if (err instanceof AppError) {
    const payload: ErrorEnvelope = {
      error: {
        code: err.code,
        message: err.message,
        requestId,
      },
    };
    return jsonResponse(
      payload,
      err.status,
      { ...corsHeaders, ...err.headers },
      requestId,
    );
  }

  const payload: ErrorEnvelope = {
    error: {
      code: "INTERNAL_ERROR",
      message: "An unexpected internal error occurred.",
      requestId,
    },
  };
  return jsonResponse(payload, 500, corsHeaders, requestId);
}

export function assertMethod(req: Request, allowed: string): void {
  if (req.method !== allowed) {
    throw new AppError(
      405,
      "METHOD_NOT_ALLOWED",
      `Method ${req.method} is not allowed. Use ${allowed}.`,
      { Allow: `${allowed}, OPTIONS` },
    );
  }
}
