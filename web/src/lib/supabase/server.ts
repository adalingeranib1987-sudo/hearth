import { createServerClient, type CookieOptions } from "@supabase/ssr";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { cookies } from "next/headers";
import { getServerSupabaseConfig } from "../env";

/**
 * Creates a cookie-aware Supabase server client for Server Components and Route Handlers.
 * Returns null when Supabase URL / Anon Key are not configured.
 */
export async function createSupabaseServerClient(): Promise<SupabaseClient | null> {
  const { url, anonKey } = getServerSupabaseConfig();
  if (!url || !anonKey || url.includes("YOUR_") || anonKey.includes("YOUR_")) {
    return null;
  }

  const cookieStore = await cookies();

  return createServerClient(url, anonKey, {
    cookies: {
      getAll() {
        return cookieStore.getAll();
      },
      setAll(cookiesToSet: Array<{ name: string; value: string; options: CookieOptions }>) {
        try {
          for (const { name, value, options } of cookiesToSet) {
            cookieStore.set(name, value, options);
          }
        } catch {
          // Called from a Server Component where cookies are read-only;
          // session refresh is handled by middleware.
        }
      },
    },
  });
}

/**
 * Creates a service-role Supabase admin client strictly for server API routes.
 * NEVER import or call this from client components.
 */
export function createSupabaseAdminClient(): SupabaseClient | null {
  if (typeof window !== "undefined") {
    throw new Error("createSupabaseAdminClient must never run in the browser.");
  }
  const { url, serviceRoleKey } = getServerSupabaseConfig();
  if (
    !url ||
    !serviceRoleKey ||
    url.includes("YOUR_") ||
    serviceRoleKey.includes("YOUR_")
  ) {
    return null;
  }

  return createClient(url, serviceRoleKey, {
    auth: {
      autoRefreshToken: false,
      persistSession: false,
    },
  });
}

/**
 * Creates a user-scoped client from a Bearer JWT header (for API clients / tests).
 */
export function createSupabaseBearerClient(
  accessToken: string,
): SupabaseClient | null {
  const { url, anonKey } = getServerSupabaseConfig();
  if (!url || !anonKey || url.includes("YOUR_") || anonKey.includes("YOUR_")) {
    return null;
  }

  return createClient(url, anonKey, {
    global: {
      headers: {
        Authorization: `Bearer ${accessToken}`,
      },
    },
    auth: {
      autoRefreshToken: false,
      persistSession: false,
    },
  });
}
