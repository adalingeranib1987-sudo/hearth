import { describe, expect, it } from "vitest";
import { AppError, errorResponse, extractErrorMessage, getRequestId } from "@/lib/errors";
import { sanitizeForLog } from "@/lib/logger";

describe("errors & envelopes", () => {
  it("preserves safe caller X-Request-Id and replaces unsafe ones", () => {
    const safeReq = new Request("http://localhost:3000/api/health", {
      headers: { "x-request-id": "req_abc12345" },
    });
    expect(getRequestId(safeReq)).toBe("req_abc12345");

    const unsafeReq = new Request("http://localhost:3000/api/health", {
      headers: { "x-request-id": "<script>alert(1)</script>" },
    });
    expect(getRequestId(unsafeReq)).toMatch(/^req_[0-9a-f-]{36}$/);
  });

  it("serializes AppError into structured JSON envelope with no-store headers", async () => {
    const res = errorResponse(
      new AppError(403, "NOT_COMMUNITY_MEMBER", "Active membership required."),
      "req_test1234",
    );
    expect(res.status).toBe(403);
    expect(res.headers.get("cache-control")).toBe("no-store");
    expect(res.headers.get("x-content-type-options")).toBe("nosniff");
    expect(res.headers.get("x-request-id")).toBe("req_test1234");

    const body = await res.json();
    expect(body).toEqual({
      error: {
        code: "NOT_COMMUNITY_MEMBER",
        message: "Active membership required.",
        requestId: "req_test1234",
      },
    });
  });

  it("masks unexpected internal errors", async () => {
    const res = errorResponse(new Error("secret db password leaked"), "req_test9999");
    expect(res.status).toBe(500);
    const body = await res.json();
    expect(body.error.code).toBe("INTERNAL_ERROR");
    expect(body.error.message).not.toContain("password");
  });

  it("extracts readable messages from envelopes", () => {
    expect(extractErrorMessage({ error: { message: "Room is full." } })).toBe(
      "Room is full.",
    );
    expect(extractErrorMessage(null, "Fallback")).toBe("Fallback");
  });
});

describe("privacy-aware logger redaction", () => {
  it("redacts sensitive keys and scrubs JWT/email/Bearer values", () => {
    const sample = {
      userId: "11111111-1111-4111-8111-111111111111",
      password: "super-secret-password",
      livekit_api_secret: "lk_secret_123",
      message: "private chat body",
      nested: {
        authorization: "Bearer eyJhbGciOiJIUzI1NiJ9.payload12345.signature12345",
        note: "Contact alice@example.com with Bearer abc.def.ghi",
      },
    };

    const sanitized = sanitizeForLog(sample) as Record<string, unknown>;
    expect(sanitized.userId).toBe("11111111-1111-4111-8111-111111111111");
    expect(sanitized.password).toBe("[REDACTED]");
    expect(sanitized.livekit_api_secret).toBe("[REDACTED]");
    expect(sanitized.message).toBe("[REDACTED]");
    const nested = sanitized.nested as Record<string, string>;
    expect(nested.authorization).toBe("[REDACTED]");
    expect(nested.note).not.toContain("alice@example.com");
    expect(nested.note).toContain("[REDACTED_EMAIL]");
    expect(nested.note).toContain("Bearer [REDACTED]");
  });

  it("handles circular references without throwing", () => {
    const obj: Record<string, unknown> = { ok: true };
    obj.self = obj;
    const sanitized = sanitizeForLog(obj) as Record<string, unknown>;
    expect(sanitized.self).toBe("[CIRCULAR]");
  });
});
