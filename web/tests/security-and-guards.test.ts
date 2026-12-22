import { describe, expect, it } from "vitest";
import {
  canModerateTargetUser,
  isUserCurrentlySuspended,
  parseJsonBody,
  sanitizeRedirectPath,
  verifyRequestOrigin,
} from "@/lib/security";

describe("security & RBAC guards", () => {
  it("enforces moderator/admin role hierarchy accurately", () => {
    // regular user cannot moderate anyone
    expect(canModerateTargetUser("a", "user", "b", "user").allowed).toBe(false);
    // moderator can moderate regular users
    expect(canModerateTargetUser("a", "platform_moderator", "b", "user").allowed).toBe(true);
    // moderator cannot moderate self
    expect(
      canModerateTargetUser("a", "platform_moderator", "a", "user").allowed,
    ).toBe(false);
    // moderator cannot moderate another moderator
    expect(
      canModerateTargetUser("a", "platform_moderator", "b", "platform_moderator").allowed,
    ).toBe(false);
    // admin can moderate a moderator
    expect(
      canModerateTargetUser("a", "platform_admin", "b", "platform_moderator").allowed,
    ).toBe(true);
    // nobody can moderate a platform_admin via API
    expect(
      canModerateTargetUser("a", "platform_admin", "b", "platform_admin").allowed,
    ).toBe(false);
  });

  it("detects active vs expired suspensions", () => {
    const future = new Date(Date.now() + 60_000).toISOString();
    const past = new Date(Date.now() - 60_000).toISOString();

    expect(isUserCurrentlySuspended("active", null)).toBe(false);
    expect(isUserCurrentlySuspended("suspended", null)).toBe(true);
    expect(isUserCurrentlySuspended("suspended", future)).toBe(true);
    expect(isUserCurrentlySuspended("suspended", past)).toBe(false);
  });

  it("prevents open redirects", () => {
    expect(sanitizeRedirectPath("/communities/books")).toBe("/communities/books");
    expect(sanitizeRedirectPath("https://evil.example")).toBe("/discover");
    expect(sanitizeRedirectPath("//evil.example")).toBe("/discover");
    expect(sanitizeRedirectPath("/\\evil")).toBe("/discover");
  });

  it("enforces JSON content-type and rejects malformed JSON", async () => {
    const badTypeReq = new Request("http://localhost:3000/api/livekit/token", {
      method: "POST",
      headers: { "content-type": "text/plain" },
      body: "{}",
    });
    await expect(parseJsonBody(badTypeReq)).rejects.toMatchObject({ status: 415 });

    const badJsonReq = new Request("http://localhost:3000/api/livekit/token", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: "{broken",
    });
    await expect(parseJsonBody(badJsonReq)).rejects.toMatchObject({ status: 400 });
  });

  it("blocks cross-origin cookie requests while allowing same-origin and Bearer JWT", () => {
    const crossOrigin = new Request("http://localhost:3000/api/account/delete", {
      method: "POST",
      headers: { origin: "https://attacker.example" },
    });
    expect(() => verifyRequestOrigin(crossOrigin)).toThrow();

    const sameOrigin = new Request("http://localhost:3000/api/account/delete", {
      method: "POST",
      headers: { origin: "http://localhost:3000" },
    });
    expect(() => verifyRequestOrigin(sameOrigin)).not.toThrow();

    const bearerReq = new Request("http://localhost:3000/api/account/delete", {
      method: "POST",
      headers: {
        origin: "https://mobile.app",
        authorization: "Bearer some.jwt.token",
      },
    });
    expect(() => verifyRequestOrigin(bearerReq)).not.toThrow();
  });
});
