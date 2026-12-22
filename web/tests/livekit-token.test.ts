import { describe, expect, it } from "vitest";
import { mintLiveKitToken } from "@/lib/livekit-server";

function decodeJwtPayload(token: string): Record<string, unknown> {
  const parts = token.split(".");
  if (parts.length !== 3 || !parts[1]) {
    throw new Error("Invalid JWT format");
  }
  const padded = parts[1].replace(/-/g, "+").replace(/_/g, "/");
  const json = Buffer.from(padded, "base64").toString("utf8");
  return JSON.parse(json) as Record<string, unknown>;
}

describe("LiveKit server token minting", () => {
  const testConfig = {
    url: "wss://test.livekit.cloud",
    apiKey: "APItestkey123456",
    apiSecret: "secret_key_that_is_long_enough_for_hs256_signing_32bytes!",
  };

  it("mints a valid speaker JWT without roomAdmin privileges", async () => {
    const result = await mintLiveKitToken(
      {
        roomName: "hearth-room-123",
        participantIdentity: "user-abc",
        participantName: "Asha",
        role: "speaker",
        canPublish: true,
      },
      testConfig,
    );

    expect(result.url).toBe("wss://test.livekit.cloud");
    const payload = decodeJwtPayload(result.token);
    expect(payload.sub).toBe("user-abc");
    expect(payload.name).toBe("Asha");
    const videoGrant = payload.video as Record<string, unknown>;
    expect(videoGrant.room).toBe("hearth-room-123");
    expect(videoGrant.roomJoin).toBe(true);
    expect(videoGrant.canSubscribe).toBe(true);
    expect(videoGrant.canPublish).toBe(true);
    expect(videoGrant.roomAdmin).toBe(false);
  });

  it("grants roomAdmin for host/moderator roles", async () => {
    const result = await mintLiveKitToken(
      {
        roomName: "hearth-room-mod",
        participantIdentity: "mod-xyz",
        participantName: "Moderator",
        role: "moderator",
        canPublish: true,
      },
      testConfig,
    );

    const payload = decodeJwtPayload(result.token);
    const videoGrant = payload.video as Record<string, unknown>;
    expect(videoGrant.roomAdmin).toBe(true);
    // TTL ~15 minutes (900s)
    expect(Number(payload.exp) - Number(payload.nbf ?? payload.iat)).toBeLessThanOrEqual(
      905,
    );
  });
});
