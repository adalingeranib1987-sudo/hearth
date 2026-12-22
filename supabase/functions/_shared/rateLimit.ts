/**
 * DB-backed atomic sliding-window rate limiter using the `check_rate_limit`
 * PostgreSQL RPC on the service-role client. Fails closed on DB/RPC error.
 */

import type { SupabaseClient } from "npm:@supabase/supabase-js@2.49.1";
import { AppError } from "./errors.ts";

export interface RateLimitConfig {
  key: string;
  maxHits: number;
  windowSeconds: number;
}

export interface RateLimitResult {
  allowed: boolean;
  remaining: number;
  resetAt: string;
  headers: Record<string, string>;
}

interface RawRateLimitRow {
  allowed?: unknown;
  remaining?: unknown;
  reset_at?: unknown;
}

export async function enforceRateLimit(
  serviceClient: SupabaseClient,
  config: RateLimitConfig,
): Promise<RateLimitResult> {
  const { data, error } = await serviceClient.rpc("check_rate_limit", {
    p_key: config.key,
    p_max_hits: config.maxHits,
    p_window_seconds: config.windowSeconds,
  });

  if (error || data === null || data === undefined) {
    // Fail closed: never allow unthrottled access to privileged endpoints.
    throw new AppError(
      503,
      "RATE_LIMIT_UNAVAILABLE",
      "Rate limiting service is temporarily unavailable. Please try again shortly.",
    );
  }

  const row = (Array.isArray(data) ? data[0] : data) as RawRateLimitRow | undefined;
  if (
    !row ||
    typeof row.allowed !== "boolean" ||
    typeof row.remaining !== "number" ||
    typeof row.reset_at !== "string"
  ) {
    throw new AppError(
      503,
      "RATE_LIMIT_UNAVAILABLE",
      "Rate limiting returned an invalid response.",
    );
  }

  const resetMs = Date.parse(row.reset_at);
  const retryAfterSeconds = Number.isFinite(resetMs)
    ? Math.max(1, Math.ceil((resetMs - Date.now()) / 1000))
    : config.windowSeconds;

  const headers: Record<string, string> = {
    "X-RateLimit-Limit": String(config.maxHits),
    "X-RateLimit-Remaining": String(Math.max(0, row.remaining)),
    "X-RateLimit-Reset": row.reset_at,
  };

  if (!row.allowed) {
    throw new AppError(
      429,
      "RATE_LIMITED",
      "Too many requests. Please wait before trying again.",
      {
        ...headers,
        "Retry-After": String(retryAfterSeconds),
      },
    );
  }

  return {
    allowed: true,
    remaining: Math.max(0, row.remaining),
    resetAt: row.reset_at,
    headers,
  };
}
