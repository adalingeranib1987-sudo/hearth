import { AppError } from "./errors";
import type { PlatformRole } from "./types";

const MAX_JSON_BYTES = 64 * 1024; // 64 KB limit for API JSON bodies

/**
 * Parse and validate JSON body with strict Content-Type and payload size checks.
 */
export async function parseJsonBody(req: Request): Promise<unknown> {
  const contentType = req.headers.get("content-type") || "";
  if (!contentType.toLowerCase().includes("application/json")) {
    throw new AppError(
      415,
      "UNSUPPORTED_MEDIA_TYPE",
      "Content-Type must be application/json.",
    );
  }

  const contentLength = req.headers.get("content-length");
  if (contentLength && Number(contentLength) > MAX_JSON_BYTES) {
    throw new AppError(413, "PAYLOAD_TOO_LARGE", "Request payload exceeds limit.");
  }

  const raw = await req.text();
  if (raw.length > MAX_JSON_BYTES) {
    throw new AppError(413, "PAYLOAD_TOO_LARGE", "Request payload exceeds limit.");
  }
  if (!raw.trim()) {
    throw new AppError(400, "INVALID_JSON", "Request body cannot be empty.");
  }

  try {
    return JSON.parse(raw) as unknown;
  } catch {
    throw new AppError(400, "INVALID_JSON", "Request body is not valid JSON.");
  }
}

/**
 * Verify Origin header for state-changing requests to mitigate CSRF when using cookies.
 * Allows requests without Origin header (same-origin curl/server calls using Bearer JWT).
 */
export function verifyRequestOrigin(req: Request): void {
  const origin = req.headers.get("origin");
  if (!origin) return;

  // Bearer token API calls are immune to ambient-cookie CSRF
  const auth = req.headers.get("authorization");
  if (auth && auth.toLowerCase().startsWith("bearer ")) return;

  const allowedEnv = (process.env.ALLOWED_ORIGINS || "")
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);

  const reqOrigin = new URL(req.url).origin;
  const appUrl = process.env.NEXT_PUBLIC_APP_URL?.trim();
  const allowed = new Set<string>([reqOrigin, ...allowedEnv]);
  if (appUrl) {
    try {
      allowed.add(new URL(appUrl).origin);
    } catch {
      // ignore invalid env URL
    }
  }

  if (!allowed.has(origin)) {
    throw new AppError(
      403,
      "CORS_ORIGIN_DENIED",
      "Origin is not allowed to perform this action.",
    );
  }
}

const ROLE_RANK: Record<PlatformRole, number> = {
  user: 0,
  platform_moderator: 1,
  platform_admin: 2,
};

export function isPlatformModeratorRole(role: PlatformRole | null | undefined): boolean {
  return role === "platform_moderator" || role === "platform_admin";
}

export function isPlatformAdminRole(role: PlatformRole | null | undefined): boolean {
  return role === "platform_admin";
}

/**
 * Enforce role hierarchy: moderators cannot suspend/action other moderators or admins.
 * Only platform_admin can take action against moderators. Nobody can self-suspend.
 */
export function canModerateTargetUser(
  actorId: string,
  actorRole: PlatformRole,
  targetId: string,
  targetRole: PlatformRole,
): { allowed: boolean; reason?: string } {
  if (!isPlatformModeratorRole(actorRole)) {
    return { allowed: false, reason: "Platform moderator role is required." };
  }
  if (actorId === targetId) {
    return { allowed: false, reason: "You cannot moderate your own account." };
  }
  if (targetRole === "platform_admin") {
    return {
      allowed: false,
      reason: "Platform administrators cannot be moderated via this endpoint.",
    };
  }
  if (ROLE_RANK[actorRole] <= ROLE_RANK[targetRole]) {
    return {
      allowed: false,
      reason: "Only a platform administrator can moderate another moderator.",
    };
  }
  return { allowed: true };
}

/**
 * Sanitize internal navigation targets to prevent open redirects.
 */
export function sanitizeRedirectPath(
  candidate: string | null | undefined,
  fallback = "/discover",
): string {
  if (!candidate || typeof candidate !== "string") return fallback;
  const trimmed = candidate.trim();
  if (!trimmed.startsWith("/") || trimmed.startsWith("//") || trimmed.includes("\\")) {
    return fallback;
  }
  return trimmed;
}

/**
 * Compute deterministic initials from a display name for avatars.
 */
export function getInitials(name: string | null | undefined): string {
  if (!name) return "?";
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "?";
  if (parts.length === 1) return (parts[0]?.slice(0, 2) || "?").toUpperCase();
  return `${parts[0]?.[0] || ""}${parts[parts.length - 1]?.[0] || ""}`.toUpperCase();
}

export function isUserCurrentlySuspended(
  accountStatus: string | null | undefined,
  suspendedUntil: string | null | undefined,
): boolean {
  if (accountStatus !== "suspended") return false;
  if (!suspendedUntil) return true;
  return new Date(suspendedUntil).getTime() > Date.now();
}

export function isValidUuid(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
    value,
  );
}
