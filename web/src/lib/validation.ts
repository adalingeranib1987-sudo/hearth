import { z } from "zod";

export const uuidSchema = z.string().uuid("Must be a valid UUID.");

export const slugSchema = z
  .string()
  .trim()
  .min(3, "Slug must be at least 3 characters.")
  .max(60, "Slug must be at most 60 characters.")
  .regex(
    /^[a-z0-9]+(?:-[a-z0-9]+)*$/,
    "Slug can only contain lowercase letters, numbers, and single hyphens.",
  );

export const usernameSchema = z
  .string()
  .trim()
  .min(3, "Username must be at least 3 characters.")
  .max(30, "Username must be at most 30 characters.")
  .regex(
    /^[a-zA-Z0-9_]+$/,
    "Username can only contain letters, numbers, and underscores.",
  );

export const isoLanguageSchema = z
  .string()
  .trim()
  .min(2)
  .max(8)
  .regex(/^[a-z]{2}(-[A-Z]{2})?$/, "Invalid ISO 639-1 language code.");

// --- Auth ---
export const signInSchema = z.object({
  email: z.string().trim().email("Enter a valid email address."),
  password: z.string().min(8, "Password must be at least 8 characters."),
});

export const signUpSchema = z.object({
  email: z.string().trim().email("Enter a valid email address."),
  password: z
    .string()
    .min(8, "Password must be at least 8 characters.")
    .max(128, "Password is too long."),
  displayName: z
    .string()
    .trim()
    .min(2, "Display name must be at least 2 characters.")
    .max(60, "Display name must be at most 60 characters."),
});

export const forgotPasswordSchema = z.object({
  email: z.string().trim().email("Enter a valid email address."),
});

// --- Profile & Privacy ---
export const profileUpdateSchema = z.object({
  display_name: z.string().trim().min(2).max(60),
  username: usernameSchema,
  bio: z.string().trim().max(500).default(""),
  languages: z.array(isoLanguageSchema).min(1, "Select at least one language.").max(10),
  timezone: z.string().trim().min(1).max(64).default("UTC"),
  theme_preference: z.enum(["light", "dark", "system"]),
});

export const privacySettingsSchema = z.object({
  discoverability: z.enum(["community_members_only", "members", "hidden"]),
  invitation_policy: z.enum([
    "anyone_in_shared_community",
    "mutual_connections",
    "nobody",
  ]),
  show_online_status: z.boolean(),
  default_mic_on: z.boolean(),
  default_camera_on: z.boolean(),
  notify_room_live: z.boolean(),
  notify_invites: z.boolean(),
  notify_join_approved: z.boolean().default(true),
  notify_new_messages: z.boolean(),
  notify_moderation: z.boolean(),
});

// --- Communities & Rooms ---
export const createCommunitySchema = z.object({
  name: z
    .string()
    .trim()
    .min(3, "Community name must be at least 3 characters.")
    .max(80, "Community name must be at most 80 characters."),
  slug: slugSchema,
  description: z
    .string()
    .trim()
    .min(10, "Description must be at least 10 characters.")
    .max(600, "Description must be at most 600 characters."),
  primary_language: isoLanguageSchema,
  visibility: z.enum(["public", "request_to_join", "invite_only"]),
  guidelines_text: z.string().trim().max(2000).optional(),
  max_room_size: z.number().int().min(2).max(50).default(12),
  topic_ids: z.array(uuidSchema).min(1, "Select at least one topic.").max(5),
});

export const createRoomSchema = z.object({
  title: z
    .string()
    .trim()
    .min(3, "Room title must be at least 3 characters.")
    .max(100, "Room title must be at most 100 characters."),
  description: z.string().trim().max(400).optional(),
  max_participants: z.number().int().min(2).max(50).default(12),
  scheduled_for: z.string().datetime().nullable().optional(),
  start_immediately: z.boolean().default(true),
});

// --- Messages & Reports ---
export const messageBodySchema = z
  .string()
  .trim()
  .min(1, "Message cannot be empty.")
  .max(2000, "Message must be at most 2,000 characters.");

export const submitReportSchema = z.object({
  targetType: z.enum(["user", "community", "room", "message"]),
  targetId: uuidSchema,
  reason: z.string().trim().min(2).max(100),
  details: z.string().trim().max(1000).optional(),
});

// --- API Route Schemas (aligned with docs/04-API-SPECIFICATION.md) ---
export const livekitTokenRequestSchema = z.object({
  roomId: uuidSchema,
});

export const roomControlActionSchema = z.enum([
  "mute_participant",
  "remove_participant",
  "lock_room",
  "unlock_room",
  "end_room",
  "start_room",
]);

export const roomControlRequestSchema = z
  .object({
    roomId: uuidSchema.optional(),
    action: roomControlActionSchema,
    targetUserId: uuidSchema.optional(),
    reason: z.string().trim().max(500).optional(),
  })
  .superRefine((val, ctx) => {
    if (
      (val.action === "mute_participant" || val.action === "remove_participant") &&
      !val.targetUserId
    ) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: "targetUserId is required for mute_participant and remove_participant.",
        path: ["targetUserId"],
      });
    }
  });

export const moderationActionTypeSchema = z.enum([
  "resolve_report",
  "dismiss_report",
  "assign_report",
  "suspend_user",
  "unsuspend_user",
  "ban_from_community",
  "unban_from_community",
  "delete_message",
  "archive_community",
]);

export const moderationActionRequestSchema = z
  .object({
    action: moderationActionTypeSchema,
    reportId: uuidSchema.optional(),
    targetUserId: uuidSchema.optional(),
    targetCommunityId: uuidSchema.optional(),
    targetMessageId: uuidSchema.optional(),
    durationHours: z.number().int().min(1).max(24 * 365).optional(),
    reason: z
      .string()
      .trim()
      .min(5, "A clear reason (at least 5 characters) is required for audit logs.")
      .max(1000, "Reason must be at most 1,000 characters."),
  })
  .superRefine((val, ctx) => {
    if (
      ["resolve_report", "dismiss_report", "assign_report"].includes(val.action) &&
      !val.reportId
    ) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: "reportId is required for report actions.",
        path: ["reportId"],
      });
    }
    if (
      ["suspend_user", "unsuspend_user"].includes(val.action) &&
      !val.targetUserId
    ) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: "targetUserId is required for suspension actions.",
        path: ["targetUserId"],
      });
    }
    if (
      ["ban_from_community", "unban_from_community"].includes(val.action) &&
      (!val.targetCommunityId || !val.targetUserId)
    ) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: "targetCommunityId and targetUserId are required.",
        path: ["targetCommunityId"],
      });
    }
    if (val.action === "delete_message" && !val.targetMessageId) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: "targetMessageId is required to delete a message.",
        path: ["targetMessageId"],
      });
    }
    if (val.action === "archive_community" && !val.targetCommunityId) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: "targetCommunityId is required.",
        path: ["targetCommunityId"],
      });
    }
  });

export const accountDeleteRequestSchema = z.object({
  confirmation: z.literal("DELETE MY ACCOUNT", {
    errorMap: () => ({
      message: 'Please type "DELETE MY ACCOUNT" exactly to confirm deletion.',
    }),
  }),
});

/**
 * Utility to generate a clean URL slug from a community name.
 */
export function slugifyCommunityName(name: string): string {
  return name
    .toLowerCase()
    .trim()
    .replace(/[^a-z0-9\s-]/g, "")
    .replace(/\s+/g, "-")
    .replace(/-+/g, "-")
    .replace(/^-|-$/g, "")
    .slice(0, 60);
}
