import { describe, expect, it } from "vitest";
import { POST as deleteAccountPost } from "@/app/api/account/delete/route";
import { GET as healthGet } from "@/app/api/health/route";
import { POST as livekitTokenPost } from "@/app/api/livekit/token/route";
import { POST as moderationActionPost } from "@/app/api/moderation/action/route";
import { POST as roomControlPost } from "@/app/api/rooms/[roomId]/control/route";

describe("API route contracts (unconfigured environment honesty)", () => {
  it("GET /api/health returns boolean flags without leaking secrets", async () => {
    const res = await healthGet(new Request("http://localhost:3000/api/health"));
    expect(res.status).toBe(200);
    const body = await res.json();
    expect(body.status).toBe("ok");
    expect(typeof body.integrations.supabaseConfigured).toBe("boolean");
    expect(typeof body.integrations.livekitConfigured).toBe("boolean");
    expect(typeof body.integrations.fcmConfigured).toBe("boolean");
    const serialized = JSON.stringify(body);
    expect(serialized).not.toContain("SECRET");
    expect(serialized).not.toContain("SERVICE_ROLE");
  });

  it("POST /api/livekit/token validates UUID and reports 503 when backend unconfigured", async () => {
    const badRes = await livekitTokenPost(
      new Request("http://localhost:3000/api/livekit/token", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ roomId: "invalid" }),
      }),
    );
    expect(badRes.status).toBe(400);
    const badJson = await badRes.json();
    expect(badJson.error.code).toBe("INVALID_INPUT");

    const unconfRes = await livekitTokenPost(
      new Request("http://localhost:3000/api/livekit/token", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ roomId: "11111111-1111-4111-8111-111111111111" }),
      }),
    );
    expect(unconfRes.status).toBe(503);
    const unconfJson = await unconfRes.json();
    expect(unconfJson.error.code).toBe("SUPABASE_UNCONFIGURED");
  });

  it("POST /api/rooms/[roomId]/control rejects invalid roomId UUID", async () => {
    const res = await roomControlPost(
      new Request("http://localhost:3000/api/rooms/bad/control", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ action: "lock_room" }),
      }),
      { params: Promise.resolve({ roomId: "bad" }) },
    );
    expect(res.status).toBe(400);
    const json = await res.json();
    expect(json.error.code).toBe("INVALID_INPUT");
  });

  it("POST /api/moderation/action rejects short reason", async () => {
    const res = await moderationActionPost(
      new Request("http://localhost:3000/api/moderation/action", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          action: "resolve_report",
          reportId: "11111111-1111-4111-8111-111111111111",
          reason: "no",
        }),
      }),
    );
    expect(res.status).toBe(400);
    const json = await res.json();
    expect(json.error.code).toBe("INVALID_INPUT");
  });

  it("POST /api/account/delete rejects incorrect confirmation phrase", async () => {
    const res = await deleteAccountPost(
      new Request("http://localhost:3000/api/account/delete", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ confirmation: "YES DELETE" }),
      }),
    );
    expect(res.status).toBe(400);
    const json = await res.json();
    expect(json.error.code).toBe("INVALID_INPUT");
  });
});
