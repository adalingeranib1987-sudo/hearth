"use client";

import { createBrowserClient } from "@supabase/ssr";
import type { SupabaseClient } from "@supabase/supabase-js";
import { getPublicEnv, isSupabaseClientConfigured } from "../env";

let browserClient: SupabaseClient | null = null;

/**
 * Returns the singleton browser Supabase client when env vars are configured,
 * or null when running in unconfigured setup mode (never returns a fake client).
 */
export function createSupabaseBrowserClient(): SupabaseClient | null {
  if (!isSupabaseClientConfigured()) {
    return null;
  }
  if (!browserClient) {
    const { supabaseUrl, supabaseAnonKey } = getPublicEnv();
    browserClient = createBrowserClient(supabaseUrl, supabaseAnonKey);
  }
  return browserClient;
}
