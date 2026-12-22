/**
 * Supabase JWT verification, service-role client factory, account status checks,
 * and platform RBAC guards aligned with docs/03-DATABASE-SCHEMA.md.
 */

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.49.1";
import { AppError } from "./errors.ts";

export type PlatformRole = "user" | "platform_moderator" | "platform_admin";
export type AccountStatus = "active" | "suspended" | "deleted";

export interface AuthContext {
  userId: string;
  accessToken: string;
  platformRole: PlatformRole;
  accountStatus: AccountStatus;
  suspendedUntil: string | null;
}

interface SupabaseEnv {
  url: string;
  anonKey: string;
  serviceRoleKey: string;
}

function getSupabaseEnv(): SupabaseEnv {
  const url = Deno.env.get("SUPABASE_URL")?.trim() ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")?.trim() ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")?.trim() ?? "";

  if (!url || !anonKey || !serviceRoleKey) {
    throw new AppError(
      500,
      "SERVER_MISCONFIGURED",
      "Server authentication environment is not configured.",
    );
  }
  return { url, anonKey, serviceRoleKey };
}

export function getServiceClient(): SupabaseClient {
  const { url, serviceRoleKey } = getSupabaseEnv();
  return createClient(url, serviceRoleKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
  });
}

export function extractBearerToken(req: Request): string {
  const header = req.headers.get("authorization") ?? "";
  const match = /^Bearer\s+(\S+)$/i.exec(header.trim());
  if (!match || !match[1]) {
    throw new AppError(
      401,
      "UNAUTHORIZED",
      "Missing or malformed Authorization Bearer token.",
    );
  }
  return match[1];
}

/**
 * Constant-time token comparison using SHA-256 digests to prevent timing leaks
 * regardless of input length.
 */
async function timingSafeTokenEqual(a: string, b: string): Promise<boolean> {
  const encoder = new TextEncoder();
  const [hashA, hashB] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(a)),
    crypto.subtle.digest("SHA-256", encoder.encode(b)),
  ]);
  const bytesA = new Uint8Array(hashA);
  const bytesB = new Uint8Array(hashB);
  let diff = 0;
  for (let i = 0; i < bytesA.length; i++) {
    diff |= bytesA[i] ^ bytesB[i];
  }
  return diff === 0;
}

/**
 * Returns true if the caller authenticated with the exact SUPABASE_SERVICE_ROLE_KEY
 * (used strictly for internal server-to-server notification triggers).
 */
export async function isServiceRoleRequest(req: Request): Promise<boolean> {
  const header = req.headers.get("authorization") ?? "";
  const match = /^Bearer\s+(\S+)$/i.exec(header.trim());
  if (!match || !match[1]) return false;

  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")?.trim() ?? "";
  if (!serviceRoleKey) return false;

  return await timingSafeTokenEqual(match[1], serviceRoleKey);
}

/**
 * Evaluates whether a public.users row is currently active, matching
 * public.is_account_active(uid) in docs/03-DATABASE-SCHEMA.md.
 */
export function isUserActive(
  accountStatus: string,
  suspendedUntil: string | null,
): boolean {
  if (accountStatus === "active") {
    if (!suspendedUntil) return true;
    const untilMs = Date.parse(suspendedUntil);
    return Number.isFinite(untilMs) ? untilMs <= Date.now() : false;
  }
  if (accountStatus === "suspended" && suspendedUntil) {
    const untilMs = Date.parse(suspendedUntil);
    return Number.isFinite(untilMs) && untilMs <= Date.now();
  }
  return false;
}

/**
 * Verifies the caller's Supabase JWT using SUPABASE_URL + SUPABASE_ANON_KEY
 * (`auth.getUser()`), loads `public.users` via the service-role client, and
 * enforces active/non-suspended account status.
 */
export async function requireAuth(
  req: Request,
  serviceClient?: SupabaseClient,
): Promise<AuthContext> {
  const { url, anonKey } = getSupabaseEnv();
  const accessToken = extractBearerToken(req);

  const anonClient = createClient(url, anonKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
    global: {
      headers: { Authorization: `Bearer ${accessToken}` },
    },
  });

  const { data: userData, error: userErr } = await anonClient.auth.getUser(
    accessToken,
  );
  if (userErr || !userData?.user?.id) {
    throw new AppError(
      401,
      "UNAUTHORIZED",
      "Invalid or expired authentication token.",
    );
  }

  const db = serviceClient ?? getServiceClient();
  const { data: appUser, error: appUserErr } = await db
    .from("users")
    .select("id, platform_role, account_status, suspended_until")
    .eq("id", userData.user.id)
    .maybeSingle();

  if (appUserErr) {
    throw new AppError(
      500,
      "INTERNAL_ERROR",
      "Unable to verify account standing.",
    );
  }

  if (!appUser) {
    throw new AppError(
      401,
      "UNAUTHORIZED",
      "Application account record was not found.",
    );
  }

  const accountStatus = appUser.account_status as AccountStatus;
  const suspendedUntil = (appUser.suspended_until as string | null) ?? null;

  if (accountStatus === "deleted") {
    throw new AppError(
      403,
      "ACCOUNT_DELETED",
      "This account has been permanently deleted.",
    );
  }

  if (!isUserActive(accountStatus, suspendedUntil)) {
    const suffix = suspendedUntil
      ? ` Suspension ends at ${new Date(suspendedUntil).toISOString()}.`
      : "";
    throw new AppError(
      403,
      "ACCOUNT_SUSPENDED",
      `Your account is currently suspended.${suffix}`,
    );
  }

  return {
    userId: appUser.id as string,
    accessToken,
    platformRole: appUser.platform_role as PlatformRole,
    accountStatus: "active",
    suspendedUntil,
  };
}

export function isPlatformModeratorRole(role: PlatformRole): boolean {
  return role === "platform_moderator" || role === "platform_admin";
}

export function requirePlatformModerator(auth: AuthContext): void {
  if (!isPlatformModeratorRole(auth.platformRole)) {
    throw new AppError(
      403,
      "INSUFFICIENT_ROLE",
      "Platform moderator or administrator privileges are required.",
    );
  }
}

export function requirePlatformAdmin(auth: AuthContext): void {
  if (auth.platformRole !== "platform_admin") {
    throw new AppError(
      403,
      "INSUFFICIENT_ROLE",
      "Platform administrator privileges are required.",
    );
  }
}
