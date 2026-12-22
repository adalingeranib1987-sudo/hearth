import { getServerIntegrationStatus } from "@/lib/env";
import { getRequestId, jsonResponse } from "@/lib/errors";
import type { HealthResponse } from "@/lib/types";

export const dynamic = "force-dynamic";

export async function GET(req: Request): Promise<Response> {
  const requestId = getRequestId(req);
  const status = getServerIntegrationStatus();

  const payload: HealthResponse = {
    status: "ok",
    service: "hearth-web",
    timestamp: new Date().toISOString(),
    integrations: {
      supabaseConfigured: status.supabaseConfigured,
      livekitConfigured: status.livekitConfigured,
      fcmConfigured: status.fcmConfigured,
    },
  };

  return jsonResponse(payload, 200, {}, requestId);
}
