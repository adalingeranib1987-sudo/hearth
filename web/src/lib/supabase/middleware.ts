import { createServerClient, type CookieOptions } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { isSupabaseClientConfigured, getPublicEnv } from "../env";

const PROTECTED_PREFIXES = [
  "/onboarding",
  "/communities",
  "/rooms",
  "/inbox",
  "/settings",
  "/admin",
];

/**
 * Refreshes the Supabase auth session on incoming requests and redirects
 * unauthenticated users away from protected routes when Supabase is configured.
 * When Supabase is NOT configured, pages load cleanly and render honest setup states.
 */
export async function updateSession(request: NextRequest): Promise<NextResponse> {
  const response = NextResponse.next({
    request: {
      headers: request.headers,
    },
  });

  if (!isSupabaseClientConfigured()) {
    return response;
  }

  const { supabaseUrl, supabaseAnonKey } = getPublicEnv();
  const pathname = request.nextUrl.pathname;

  const supabase = createServerClient(supabaseUrl, supabaseAnonKey, {
    cookies: {
      getAll() {
        return request.cookies.getAll();
      },
      setAll(cookiesToSet: Array<{ name: string; value: string; options: CookieOptions }>) {
        for (const { name, value } of cookiesToSet) {
          request.cookies.set(name, value);
        }
        for (const { name, value, options } of cookiesToSet) {
          response.cookies.set(name, value, options);
        }
      },
    },
  });

  const {
    data: { user },
  } = await supabase.auth.getUser();

  const isProtected = PROTECTED_PREFIXES.some(
    (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
  );

  if (!user && isProtected) {
    const redirectUrl = request.nextUrl.clone();
    redirectUrl.pathname = "/auth";
    redirectUrl.searchParams.set("next", `${pathname}${request.nextUrl.search}`);
    return NextResponse.redirect(redirectUrl);
  }

  // Enforce RBAC hint early on /admin (API routes & page ALSO enforce strictly server-side)
  if (user && (pathname === "/admin" || pathname.startsWith("/admin/"))) {
    const { data: appUser } = await supabase
      .from("users")
      .select("platform_role, account_status")
      .eq("id", user.id)
      .maybeSingle();

    const isMod =
      appUser &&
      appUser.account_status === "active" &&
      (appUser.platform_role === "platform_moderator" ||
        appUser.platform_role === "platform_admin");

    if (!isMod) {
      // Allow /admin page to render its crisp 403 Forbidden state for clarity
      return response;
    }
  }

  return response;
}
