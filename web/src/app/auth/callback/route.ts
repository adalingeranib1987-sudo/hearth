import { NextResponse } from "next/server";
import { sanitizeRedirectPath } from "@/lib/security";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export async function GET(request: Request) {
  const { searchParams, origin } = new URL(request.url);
  const code = searchParams.get("code");
  const oauthError = searchParams.get("error");
  const next = sanitizeRedirectPath(searchParams.get("next"), "/discover");

  if (oauthError) {
    return NextResponse.redirect(`${origin}/auth?error=oauth_denied`);
  }

  if (code) {
    const supabase = await createSupabaseServerClient();
    if (supabase) {
      const { data, error } = await supabase.auth.exchangeCodeForSession(code);
      if (!error && data.user) {
        const [{ data: appUser }, { data: profile }] = await Promise.all([
          supabase
            .from("users")
            .select("account_status, suspended_until")
            .eq("id", data.user.id)
            .maybeSingle(),
          supabase
            .from("profiles")
            .select("onboarding_completed")
            .eq("user_id", data.user.id)
            .maybeSingle(),
        ]);

        if (appUser?.account_status === "deleted") {
          await supabase.auth.signOut();
          return NextResponse.redirect(`${origin}/auth?error=account_deleted`);
        }

        if (appUser?.account_status === "suspended") {
          const stillSuspended =
            !appUser.suspended_until ||
            new Date(appUser.suspended_until).getTime() > Date.now();
          if (stillSuspended) {
            await supabase.auth.signOut();
            return NextResponse.redirect(`${origin}/auth?error=account_suspended`);
          }
        }

        // First-time OAuth users (e.g. Google Sign-In) complete onboarding first
        if (
          profile &&
          !profile.onboarding_completed &&
          !next.startsWith("/settings")
        ) {
          return NextResponse.redirect(`${origin}/onboarding`);
        }

        return NextResponse.redirect(`${origin}${next}`);
      }
    }
  }

  return NextResponse.redirect(`${origin}/auth?error=callback_failed`);
}
