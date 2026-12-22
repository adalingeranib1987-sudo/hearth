/**
 * Environment configuration helpers.
 * Strictly separates browser-safe flags from server-only credentials.
 * Never returns secret values to client components or API responses.
 */

function isPopulated(value: string | undefined): boolean {
  if (!value) return false;
  const trimmed = value.trim();
  if (!trimmed) return false;
  if (trimmed.includes("YOUR_") || trimmed.includes("xxxxx")) return false;
  return true;
}

export function isSupabaseClientConfigured(): boolean {
  return (
    isPopulated(process.env.NEXT_PUBLIC_SUPABASE_URL) &&
    isPopulated(process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY)
  );
}

export function isLiveKitClientConfigured(): boolean {
  return isPopulated(process.env.NEXT_PUBLIC_LIVEKIT_URL);
}

export function getPublicEnv() {
  return {
    appUrl: process.env.NEXT_PUBLIC_APP_URL || "http://localhost:3000",
    supabaseUrl: process.env.NEXT_PUBLIC_SUPABASE_URL?.trim() || "",
    supabaseAnonKey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY?.trim() || "",
    livekitUrl: process.env.NEXT_PUBLIC_LIVEKIT_URL?.trim() || "",
  };
}

/**
 * Server-only readiness check. Only call from API routes or Server Components.
 */
export function getServerIntegrationStatus() {
  const supabaseUrl =
    process.env.SUPABASE_URL || process.env.NEXT_PUBLIC_SUPABASE_URL;
  const supabaseAnonKey =
    process.env.SUPABASE_ANON_KEY || process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  const supabaseServiceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;

  const livekitUrl =
    process.env.LIVEKIT_URL || process.env.NEXT_PUBLIC_LIVEKIT_URL;
  const livekitApiKey = process.env.LIVEKIT_API_KEY;
  const livekitApiSecret = process.env.LIVEKIT_API_SECRET;

  const fcmProjectId = process.env.FCM_PROJECT_ID;
  const fcmClientEmail = process.env.FCM_CLIENT_EMAIL;
  const fcmPrivateKey = process.env.FCM_PRIVATE_KEY;

  return {
    supabaseConfigured:
      isPopulated(supabaseUrl) &&
      isPopulated(supabaseAnonKey) &&
      isPopulated(supabaseServiceKey),
    supabaseAuthConfigured:
      isPopulated(supabaseUrl) && isPopulated(supabaseAnonKey),
    livekitConfigured:
      isPopulated(livekitUrl) &&
      isPopulated(livekitApiKey) &&
      isPopulated(livekitApiSecret),
    fcmConfigured:
      isPopulated(fcmProjectId) &&
      isPopulated(fcmClientEmail) &&
      isPopulated(fcmPrivateKey),
  };
}

export function getServerSupabaseConfig() {
  const url = (
    process.env.SUPABASE_URL || process.env.NEXT_PUBLIC_SUPABASE_URL || ""
  ).trim();
  const anonKey = (
    process.env.SUPABASE_ANON_KEY ||
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ||
    ""
  ).trim();
  const serviceRoleKey = (process.env.SUPABASE_SERVICE_ROLE_KEY || "").trim();
  return { url, anonKey, serviceRoleKey };
}

export function getServerLiveKitConfig() {
  const url = (
    process.env.LIVEKIT_URL || process.env.NEXT_PUBLIC_LIVEKIT_URL || ""
  ).trim();
  const apiKey = (process.env.LIVEKIT_API_KEY || "").trim();
  const apiSecret = (process.env.LIVEKIT_API_SECRET || "").trim();
  return { url, apiKey, apiSecret };
}
