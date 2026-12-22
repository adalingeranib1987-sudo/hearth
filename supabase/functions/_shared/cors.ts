/**
 * Strict CORS allowlist enforcement using ALLOWED_ORIGINS env variable.
 * Never emits wildcard '*' on authenticated responses or allows credentials
 * for untrusted origins.
 */

import { AppError, errorResponse } from "./errors.ts";

const ALLOWED_METHODS = "POST, OPTIONS";
const ALLOWED_HEADERS =
  "authorization, x-client-info, apikey, content-type, x-request-id";

export interface CorsResolution {
  allowed: boolean;
  origin: string | null;
  headers: Record<string, string>;
}

function normalizeOrigin(raw: string): string {
  return raw.trim().replace(/\/+$/, "").toLowerCase();
}

function parseAllowedOrigins(): Set<string> {
  const raw = Deno.env.get("ALLOWED_ORIGINS") ?? "";
  const origins = new Set<string>();
  for (const part of raw.split(",")) {
    const normalized = normalizeOrigin(part);
    // Explicitly ignore empty entries and wildcard '*' so misconfiguration
    // can never relax credentialed CORS checks.
    if (!normalized || normalized === "*") continue;
    origins.add(normalized);
  }
  return origins;
}

export function resolveCors(req: Request): CorsResolution {
  const originHeader = req.headers.get("origin");
  if (!originHeader) {
    // Non-browser clients (Flutter native, server-to-server) send no Origin.
    return {
      allowed: true,
      origin: null,
      headers: { Vary: "Origin" },
    };
  }

  const normalized = normalizeOrigin(originHeader);
  const allowlist = parseAllowedOrigins();

  if (!allowlist.has(normalized)) {
    return {
      allowed: false,
      origin: originHeader,
      headers: { Vary: "Origin" },
    };
  }

  return {
    allowed: true,
    origin: originHeader,
    headers: {
      "Access-Control-Allow-Origin": originHeader,
      "Access-Control-Allow-Credentials": "true",
      "Access-Control-Allow-Methods": ALLOWED_METHODS,
      "Access-Control-Allow-Headers": ALLOWED_HEADERS,
      "Access-Control-Max-Age": "600",
      Vary: "Origin",
    },
  };
}

export function assertCorsAllowed(cors: CorsResolution): void {
  if (!cors.allowed) {
    throw new AppError(
      403,
      "CORS_ORIGIN_DENIED",
      "Request origin is not permitted.",
    );
  }
}

export function handlePreflight(
  req: Request,
  cors: CorsResolution,
  requestId: string,
): Response | null {
  if (req.method !== "OPTIONS") return null;

  if (!cors.allowed) {
    return errorResponse(
      new AppError(403, "CORS_ORIGIN_DENIED", "Request origin is not permitted."),
      requestId,
      cors.headers,
    );
  }

  return new Response(null, {
    status: 204,
    headers: {
      ...cors.headers,
      "X-Request-Id": requestId,
      "Cache-Control": "no-store",
    },
  });
}
