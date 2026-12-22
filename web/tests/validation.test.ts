import { describe, expect, it } from "vitest";
import {
  accountDeleteRequestSchema,
  createCommunitySchema,
  createRoomSchema,
  livekitTokenRequestSchema,
  moderationActionRequestSchema,
  roomControlRequestSchema,
  slugifyCommunityName,
  submitReportSchema,
} from "@/lib/validation";

const VALID_UUID = "11111111-1111-4111-8111-111111111111";
const VALID_UUID_2 = "22222222-2222-4222-8222-222222222222";

describe("validation schemas", () => {
  it("slugifies community names cleanly", () => {
    expect(slugifyCommunityName("Sunday Essays & Tea!")).toBe("sunday-essays-tea");
    expect(slugifyCommunityName("  Local   Trails -- 2026 ")).toBe("local-trails-2026");
  });

  it("validates createCommunitySchema", () => {
    const ok = createCommunitySchema.safeParse({
      name: "Evening Books",
      slug: "evening-books",
      description: "A calm reading circle for translated fiction and essays.",
      primary_language: "en",
      visibility: "public",
      max_room_size: 12,
      topic_ids: [VALID_UUID],
    });
    expect(ok.success).toBe(true);

    const badSlug = createCommunitySchema.safeParse({
      name: "Evening Books",
      slug: "Invalid Slug!",
      description: "A calm reading circle for translated fiction and essays.",
      primary_language: "en",
      visibility: "public",
      max_room_size: 12,
      topic_ids: [VALID_UUID],
    });
    expect(badSlug.success).toBe(false);
  });

  it("validates createRoomSchema capacity bounds", () => {
    expect(
      createRoomSchema.safeParse({ title: "Reading Hour", max_participants: 8 }).success,
    ).toBe(true);
    expect(
      createRoomSchema.safeParse({ title: "Reading Hour", max_participants: 1 }).success,
    ).toBe(false);
    expect(
      createRoomSchema.safeParse({ title: "Reading Hour", max_participants: 100 }).success,
    ).toBe(false);
  });

  it("requires targetUserId for mute_participant and remove_participant", () => {
    expect(
      roomControlRequestSchema.safeParse({ action: "mute_participant" }).success,
    ).toBe(false);
    expect(
      roomControlRequestSchema.safeParse({
        action: "remove_participant",
        targetUserId: VALID_UUID,
      }).success,
    ).toBe(true);
    expect(roomControlRequestSchema.safeParse({ action: "lock_room" }).success).toBe(true);
  });

  it("enforces moderationActionRequestSchema required targets and reason length", () => {
    expect(
      moderationActionRequestSchema.safeParse({
        action: "resolve_report",
        reason: "ok",
      }).success,
    ).toBe(false);

    expect(
      moderationActionRequestSchema.safeParse({
        action: "resolve_report",
        reportId: VALID_UUID,
        reason: "Reviewed evidence and warned participant.",
      }).success,
    ).toBe(true);

    expect(
      moderationActionRequestSchema.safeParse({
        action: "ban_from_community",
        targetCommunityId: VALID_UUID,
        reason: "Repeated disruption across rooms.",
      }).success,
    ).toBe(false);

    expect(
      moderationActionRequestSchema.safeParse({
        action: "ban_from_community",
        targetCommunityId: VALID_UUID,
        targetUserId: VALID_UUID_2,
        reason: "Repeated disruption across rooms.",
      }).success,
    ).toBe(true);
  });

  it("enforces exact confirmation phrase for account deletion", () => {
    expect(
      accountDeleteRequestSchema.safeParse({ confirmation: "delete my account" }).success,
    ).toBe(false);
    expect(
      accountDeleteRequestSchema.safeParse({ confirmation: "DELETE MY ACCOUNT" }).success,
    ).toBe(true);
  });

  it("validates livekitTokenRequestSchema and submitReportSchema", () => {
    expect(livekitTokenRequestSchema.safeParse({ roomId: "not-a-uuid" }).success).toBe(false);
    expect(livekitTokenRequestSchema.safeParse({ roomId: VALID_UUID }).success).toBe(true);
    expect(
      submitReportSchema.safeParse({
        targetType: "message",
        targetId: VALID_UUID,
        reason: "harassment",
      }).success,
    ).toBe(true);
  });
});
