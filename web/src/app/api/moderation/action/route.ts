import { authenticateApiRequest, enforceRateLimit } from "@/lib/auth-guards";
import { AppError, errorResponse, getRequestId, jsonResponse } from "@/lib/errors";
import { livekitRemoveParticipant } from "@/lib/livekit-server";
import { createLogger } from "@/lib/logger";
import {
  canModerateTargetUser,
  parseJsonBody,
  verifyRequestOrigin,
} from "@/lib/security";
import type { PlatformRole } from "@/lib/types";
import { moderationActionRequestSchema } from "@/lib/validation";

export const dynamic = "force-dynamic";

export async function POST(req: Request): Promise<Response> {
  const requestId = getRequestId(req);
  const log = createLogger("/api/moderation/action", requestId);

  try {
    verifyRequestOrigin(req);

    const body = await parseJsonBody(req);
    const parsed = moderationActionRequestSchema.safeParse(body);
    if (!parsed.success) {
      throw new AppError(
        400,
        "INVALID_INPUT",
        parsed.error.issues[0]?.message || "Invalid moderation action payload.",
      );
    }

    const input = parsed.data;
    const ctx = await authenticateApiRequest(req, { requireModerator: true });
    const { adminClient, userId: actorId, platformRole: actorRole } = ctx;

    // Rate limit: 60 moderation actions / 60s per moderator
    await enforceRateLimit(adminClient, `moderation_action:${actorId}`, 60, 60);

    let expiresAt: string | null = null;

    // Role hierarchy check when targeting a user
    if (
      input.targetUserId &&
      ["suspend_user", "unsuspend_user", "ban_from_community"].includes(input.action)
    ) {
      const { data: targetUser } = await adminClient
        .from("users")
        .select("id, platform_role")
        .eq("id", input.targetUserId)
        .maybeSingle();

      if (!targetUser) {
        throw new AppError(404, "NOT_FOUND", "Target user not found.");
      }

      const check = canModerateTargetUser(
        actorId,
        actorRole,
        targetUser.id,
        targetUser.platform_role as PlatformRole,
      );
      if (!check.allowed) {
        throw new AppError(
          403,
          "ROLE_HIERARCHY_DENIED",
          check.reason || "You cannot moderate this user.",
        );
      }
    }

    switch (input.action) {
      case "assign_report": {
        const { error } = await adminClient
          .from("reports")
          .update({
            status: "under_review",
            assigned_moderator_id: actorId,
          })
          .eq("id", input.reportId!);
        if (error) throw new AppError(500, "INTERNAL_ERROR", "Could not assign report.");
        break;
      }

      case "resolve_report": {
        const { error } = await adminClient
          .from("reports")
          .update({
            status: "resolved",
            assigned_moderator_id: actorId,
            resolution_note: input.reason,
          })
          .eq("id", input.reportId!);
        if (error) throw new AppError(500, "INTERNAL_ERROR", "Could not resolve report.");
        break;
      }

      case "dismiss_report": {
        const { error } = await adminClient
          .from("reports")
          .update({
            status: "dismissed",
            assigned_moderator_id: actorId,
            resolution_note: input.reason,
          })
          .eq("id", input.reportId!);
        if (error) throw new AppError(500, "INTERNAL_ERROR", "Could not dismiss report.");
        break;
      }

      case "suspend_user": {
        const hours = input.durationHours ?? 24;
        expiresAt = new Date(Date.now() + hours * 3600 * 1000).toISOString();
        const { error } = await adminClient
          .from("users")
          .update({
            account_status: "suspended",
            suspended_until: expiresAt,
          })
          .eq("id", input.targetUserId!);
        if (error) throw new AppError(500, "INTERNAL_ERROR", "Could not suspend user.");

        // Best-effort eject from any active LiveKit rooms
        const { data: activeSessions } = await adminClient
          .from("room_participants")
          .select("room_id, rooms(livekit_room_name)")
          .eq("user_id", input.targetUserId!)
          .eq("status", "joined")
          .is("left_at", null);

        for (const session of activeSessions || []) {
          const roomObj = Array.isArray(session.rooms)
            ? session.rooms[0]
            : session.rooms;
          const lkName = (roomObj as { livekit_room_name?: string } | null)
            ?.livekit_room_name;
          if (lkName) {
            try {
              await livekitRemoveParticipant(lkName, input.targetUserId!);
            } catch {
              // continue cleanup even if LiveKit is unconfigured or participant already left
            }
          }
          await adminClient
            .from("room_participants")
            .update({ status: "removed", left_at: new Date().toISOString() })
            .eq("room_id", session.room_id)
            .eq("user_id", input.targetUserId!);
        }

        // Notify user inside app
        await adminClient.from("notifications").insert({
          user_id: input.targetUserId!,
          type: "moderation_notice",
          title: "Account temporarily suspended",
          body: `Your account has been suspended for ${hours} hours for a guideline violation.`,
          data: { route: "/guidelines" },
        });
        break;
      }

      case "unsuspend_user": {
        const { error } = await adminClient
          .from("users")
          .update({
            account_status: "active",
            suspended_until: null,
          })
          .eq("id", input.targetUserId!);
        if (error) throw new AppError(500, "INTERNAL_ERROR", "Could not restore user.");

        await adminClient.from("notifications").insert({
          user_id: input.targetUserId!,
          type: "moderation_notice",
          title: "Account restored",
          body: "Your account suspension has been lifted. Welcome back to Hearth.",
          data: { route: "/discover" },
        });
        break;
      }

      case "ban_from_community": {
        const { error } = await adminClient.from("community_memberships").upsert(
          {
            community_id: input.targetCommunityId!,
            user_id: input.targetUserId!,
            role: "member",
            status: "banned",
          },
          { onConflict: "community_id,user_id" },
        );
        if (error) {
          throw new AppError(500, "INTERNAL_ERROR", "Could not ban user from community.");
        }
        break;
      }

      case "unban_from_community": {
        const { error } = await adminClient
          .from("community_memberships")
          .update({ status: "left" })
          .eq("community_id", input.targetCommunityId!)
          .eq("user_id", input.targetUserId!)
          .eq("status", "banned");
        if (error) {
          throw new AppError(500, "INTERNAL_ERROR", "Could not unban user.");
        }
        break;
      }

      case "delete_message": {
        const { error } = await adminClient
          .from("messages")
          .update({ deleted_at: new Date().toISOString(), deleted_by: actorId })
          .eq("id", input.targetMessageId!);
        if (error) throw new AppError(500, "INTERNAL_ERROR", "Could not delete message.");
        break;
      }

      case "archive_community": {
        if (actorRole !== "platform_admin") {
          throw new AppError(
            403,
            "INSUFFICIENT_ROLE",
            "Only a platform administrator can archive a community.",
          );
        }
        const { error } = await adminClient
          .from("communities")
          .update({ is_archived: true })
          .eq("id", input.targetCommunityId!);
        if (error) {
          throw new AppError(500, "INTERNAL_ERROR", "Could not archive community.");
        }
        await adminClient
          .from("rooms")
          .update({
            status: "ended",
            is_locked: false,
            ended_at: new Date().toISOString(),
          })
          .eq("community_id", input.targetCommunityId!)
          .in("status", ["scheduled", "live", "locked"]);
        break;
      }
    }

    // Write immutable audit row
    const { data: auditRow, error: auditErr } = await adminClient
      .from("moderation_actions")
      .insert({
        actor_id: actorId,
        action_type: input.action,
        target_user_id: input.targetUserId ?? null,
        target_community_id: input.targetCommunityId ?? null,
        report_id: input.reportId ?? null,
        reason: input.reason,
        expires_at: expiresAt,
      })
      .select("id")
      .single();

    if (auditErr) {
      log.error("audit_log_insert_failed", { action: input.action, actorId });
    }

    log.info("moderation_action_executed", {
      action: input.action,
      actorId,
      auditId: auditRow?.id,
    });

    return jsonResponse(
      { ok: true, actionId: auditRow?.id ?? null },
      200,
      {},
      requestId,
    );
  } catch (err) {
    log.warn("moderation_action_failed", { err });
    return errorResponse(err, requestId);
  }
}
