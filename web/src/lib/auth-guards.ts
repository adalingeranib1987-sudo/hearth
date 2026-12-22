import type { SupabaseClient } from "@supabase/supabase-js";
import { AppError } from "./errors";
import { isPlatformModeratorRole, isUserCurrentlySuspended } from "./security";
import {
  createSupabaseAdminClient,
  createSupabaseBearerClient,
  createSupabaseServerClient,
} from "./supabase/server";
import type { PlatformRole } from "./types";

export interface AuthenticatedContext {
  userId: string;
  email: string | undefined;
  platformRole: PlatformRole;
  accountStatus: string;
  suspendedUntil: string | null;
  guidelinesAcceptedVersion: string | null;
  displayName: string;
  adminClient: SupabaseClient;
}

/**
 * Authenticates an API request using either Authorization: Bearer <jwt>
 * or Supabase SSR cookies, verifies active account status, and returns
 * a service-role admin client strictly for server-side execution.
 */
export async function authenticateApiRequest(
  req: Request,
  options: { allowSuspended?: boolean; requireModerator?: boolean } = {},
): Promise<AuthenticatedContext> {
  const adminClient = createSupabaseAdminClient();
  if (!adminClient) {
    throw new AppError(
      503,
      "SUPABASE_UNCONFIGURED",
      "Supabase backend credentials are not configured on this server. Set SUPABASE_URL, SUPABASE_ANON_KEY, and SUPABASE_SERVICE_ROLE_KEY.",
    );
  }

  let authUser: { id: string; email?: string } | null = null;

  const authHeader = req.headers.get("authorization");
  if (authHeader && authHeader.toLowerCase().startsWith("bearer ")) {
    const token = authHeader.slice(7).trim();
    if (!token) {
      throw new AppError(401, "UNAUTHORIZED", "Empty bearer token.");
    }
    const bearerClient = createSupabaseBearerClient(token);
    if (!bearerClient) {
      throw new AppError(503, "SUPABASE_UNCONFIGURED", "Supabase client is not configured.");
    }
    const { data, error } = await bearerClient.auth.getUser(token);
    if (error || !data.user) {
      throw new AppError(401, "UNAUTHORIZED", "Invalid or expired access token.");
    }
    authUser = { id: data.user.id, email: data.user.email };
  } else {
    const serverClient = await createSupabaseServerClient();
    if (!serverClient) {
      throw new AppError(503, "SUPABASE_UNCONFIGURED", "Supabase client is not configured.");
    }
    const { data, error } = await serverClient.auth.getUser();
    if (error || !data.user) {
      throw new AppError(401, "UNAUTHORIZED", "Authentication is required.");
    }
    authUser = { id: data.user.id, email: data.user.email };
  }

  const [{ data: appUser, error: userErr }, { data: profile }] = await Promise.all([
    adminClient
      .from("users")
      .select("id, platform_role, account_status, suspended_until")
      .eq("id", authUser.id)
      .maybeSingle(),
    adminClient
      .from("profiles")
      .select("display_name, guidelines_accepted_version")
      .eq("user_id", authUser.id)
      .maybeSingle(),
  ]);

  if (userErr || !appUser) {
    throw new AppError(403, "FORBIDDEN", "Application user record not found.");
  }

  if (appUser.account_status === "deleted") {
    throw new AppError(403, "ACCOUNT_DELETED", "This account has been deleted.");
  }

  if (
    !options.allowSuspended &&
    isUserCurrentlySuspended(appUser.account_status, appUser.suspended_until)
  ) {
    const untilMsg = appUser.suspended_until
      ? ` until ${new Date(appUser.suspended_until).toUTCString()}`
      : "";
    throw new AppError(
      403,
      "ACCOUNT_SUSPENDED",
      `Your account is currently suspended${untilMsg}.`,
    );
  }

  const platformRole = appUser.platform_role as PlatformRole;

  if (options.requireModerator && !isPlatformModeratorRole(platformRole)) {
    throw new AppError(
      403,
      "INSUFFICIENT_ROLE",
      "Platform moderator or administrator permissions are required.",
    );
  }

  return {
    userId: authUser.id,
    email: authUser.email,
    platformRole,
    accountStatus: appUser.account_status,
    suspendedUntil: appUser.suspended_until,
    guidelinesAcceptedVersion: profile?.guidelines_accepted_version ?? null,
    displayName: profile?.display_name || "Hearth Member",
    adminClient,
  };
}

/**
 * Invokes PostgreSQL atomic sliding-window rate limiter RPC `check_rate_limit`.
 * Fails closed with 503 if unavailable in production or 429 when exceeded.
 */
export async function enforceRateLimit(
  adminClient: SupabaseClient,
  key: string,
  maxHits: number,
  windowSeconds: number,
): Promise<void> {
  const { data, error } = await adminClient.rpc("check_rate_limit", {
    p_key: key,
    p_max_hits: maxHits,
    p_window_seconds: windowSeconds,
  });

  if (error) {
    throw new AppError(
      503,
      "RATE_LIMIT_UNAVAILABLE",
      "Rate limiting service is temporarily unavailable.",
    );
  }

  const result = Array.isArray(data) ? data[0] : data;
  if (result && typeof result === "object" && "allowed" in result && !result.allowed) {
    const resetAt =
      "reset_at" in result && typeof result.reset_at === "string"
        ? result.reset_at
        : undefined;
    const headers: Record<string, string> = resetAt
      ? {
          "Retry-After": String(
            Math.max(1, Math.ceil((new Date(resetAt).getTime() - Date.now()) / 1000)),
          ),
        }
      : { "Retry-After": String(windowSeconds) };
    throw new AppError(
      429,
      "RATE_LIMITED",
      "Too many requests. Please wait a moment and try again.",
      headers,
    );
  }
}
