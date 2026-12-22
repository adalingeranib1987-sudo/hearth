"use client";

import {
  Archive,
  CheckCircle2,
  ClipboardList,
  Flag,
  RefreshCw,
  RotateCcw,
  Shield,
  Users,
  XCircle,
} from "lucide-react";
import { useCallback, useEffect, useState } from "react";
import { ConfirmModal } from "@/components/ConfirmModal";
import { ListSkeleton } from "@/components/Skeleton";
import {
  EmptyState,
  ErrorState,
  ForbiddenState,
  SetupRequiredState,
} from "@/components/StateViews";
import { ROLE_LABELS } from "@/lib/constants";
import { isSupabaseClientConfigured } from "@/lib/env";
import { extractErrorMessage } from "@/lib/errors";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type {
  AppUser,
  Community,
  ModerationAction,
  PlatformRole,
  Report,
  ReportStatus,
} from "@/lib/types";
import styles from "./admin.module.css";

type AdminTab = "reports" | "users" | "communities" | "audit";

interface ModUserRow extends AppUser {
  profiles?: { display_name: string; username: string } | null;
}

export default function AdminDashboardPage() {
  const configured = isSupabaseClientConfigured();

  const [authState, setAuthState] = useState<"loading" | "authorized" | "forbidden">(
    configured ? "loading" : "forbidden",
  );
  const [actorRole, setActorRole] = useState<PlatformRole>("user");
  const [tab, setTab] = useState<AdminTab>("reports");
  const [loading, setLoading] = useState(configured);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  // Filters
  const [reportStatusFilter, setReportStatusFilter] = useState<string>("open");
  const [userSearch, setUserSearch] = useState("");

  // Data
  const [reports, setReports] = useState<Report[]>([]);
  const [users, setUsers] = useState<ModUserRow[]>([]);
  const [communities, setCommunities] = useState<Community[]>([]);
  const [auditLogs, setAuditLogs] = useState<ModerationAction[]>([]);

  // Action Modal
  const [pendingAction, setPendingAction] = useState<{
    action:
      | "resolve_report"
      | "dismiss_report"
      | "assign_report"
      | "suspend_user"
      | "unsuspend_user"
      | "archive_community";
    title: string;
    subtitle: string;
    danger?: boolean;
    reportId?: string;
    targetUserId?: string;
    targetCommunityId?: string;
  } | null>(null);
  const [reason, setReason] = useState("");
  const [durationHours, setDurationHours] = useState(24);
  const [submitting, setSubmitting] = useState(false);

  const loadData = useCallback(async () => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setLoading(true);
    setError(null);
    try {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!user) {
        setAuthState("forbidden");
        setLoading(false);
        return;
      }

      const { data: appUser } = await supabase
        .from("users")
        .select("platform_role, account_status")
        .eq("id", user.id)
        .maybeSingle();

      const isMod =
        appUser &&
        appUser.account_status === "active" &&
        (appUser.platform_role === "platform_moderator" ||
          appUser.platform_role === "platform_admin");

      if (!isMod) {
        setAuthState("forbidden");
        setLoading(false);
        return;
      }

      setActorRole(appUser.platform_role as PlatformRole);
      setAuthState("authorized");

      const [repRes, usrRes, commRes, audRes] = await Promise.all([
        supabase
          .from("reports")
          .select("*")
          .order("created_at", { ascending: false })
          .limit(100),
        supabase
          .from("users")
          .select("*, profiles(display_name, username)")
          .order("created_at", { ascending: false })
          .limit(100),
        supabase
          .from("communities")
          .select("*")
          .order("created_at", { ascending: false })
          .limit(100),
        supabase
          .from("moderation_actions")
          .select("*")
          .order("created_at", { ascending: false })
          .limit(100),
      ]);

      const rawReports = (!repRes.error && repRes.data ? repRes.data : []) as unknown as Report[];
      const rawAudits = (!audRes.error && audRes.data ? audRes.data : []) as unknown as ModerationAction[];
      const profileIds = Array.from(
        new Set([
          ...rawReports.map((r) => r.reporter_id),
          ...rawAudits.map((a) => a.actor_id),
        ]),
      ).filter(Boolean);

      const pMap = new Map<
        string,
        { user_id: string; display_name: string; username: string | null }
      >();
      if (profileIds.length > 0) {
        const { data: profs } = await supabase
          .from("profiles")
          .select("user_id, display_name, username")
          .in("user_id", profileIds);
        for (const p of profs || []) {
          pMap.set(p.user_id as string, {
            user_id: p.user_id as string,
            display_name: (p.display_name as string) || "Member",
            username: (p.username as string | null) ?? null,
          });
        }
      }

      if (repRes.data) {
        setReports(
          rawReports.map((r) => ({
            ...r,
            reporter: pMap.get(r.reporter_id),
          })),
        );
      }
      if (usrRes.data) setUsers(usrRes.data as unknown as ModUserRow[]);
      if (commRes.data) setCommunities(commRes.data as Community[]);
      if (audRes.data) {
        setAuditLogs(
          rawAudits.map((a) => ({
            ...a,
            actor: pMap.get(a.actor_id),
          })),
        );
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load moderation console.");
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    if (configured) loadData();
  }, [configured, loadData]);

  async function executeModerationAction() {
    if (!pendingAction) return;
    if (reason.trim().length < 5) {
      setError("Please enter a reason (at least 5 characters) for the immutable audit log.");
      return;
    }

    setSubmitting(true);
    setError(null);
    setNotice(null);
    try {
      const res = await fetch("/api/moderation/action", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          action: pendingAction.action,
          reportId: pendingAction.reportId,
          targetUserId: pendingAction.targetUserId,
          targetCommunityId: pendingAction.targetCommunityId,
          ...(pendingAction.action === "suspend_user" ? { durationHours } : {}),
          reason: reason.trim(),
        }),
      });
      const json = await res.json();
      if (!res.ok) {
        setError(extractErrorMessage(json, "Moderation action failed."));
        return;
      }

      setNotice(
        `Action recorded (${pendingAction.action}). Audit ID: ${json?.actionId?.slice(0, 8) || "logged"}.`,
      );
      setPendingAction(null);
      setReason("");
      await loadData();
    } catch {
      setError("Could not reach /api/moderation/action.");
    } finally {
      setSubmitting(false);
    }
  }

  if (!configured) {
    return (
      <div className="container-wide page-section">
        <SetupRequiredState
          service="Supabase"
          description="The /admin Moderation Console is strictly RBAC-protected and requires live Supabase credentials."
        />
      </div>
    );
  }

  if (authState === "loading") {
    return (
      <div className="container-wide page-section">
        <ListSkeleton rows={5} />
      </div>
    );
  }

  if (authState === "forbidden") {
    return (
      <div className="container-form page-section">
        <ForbiddenState
          title="403 — Moderator Access Required"
          description="This console is restricted to active platform moderators and administrators. Every moderation action is recorded in an immutable audit log."
        />
      </div>
    );
  }

  const filteredReports = reports.filter((r) =>
    reportStatusFilter === "all" ? true : r.status === reportStatusFilter,
  );
  const filteredUsers = users.filter((u) => {
    if (!userSearch.trim()) return true;
    const q = userSearch.trim().toLowerCase();
    return (
      u.id.toLowerCase().includes(q) ||
      u.profiles?.display_name?.toLowerCase().includes(q) ||
      u.profiles?.username?.toLowerCase().includes(q)
    );
  });

  const openReportCount = reports.filter((r) => r.status === "open").length;
  const suspendedCount = users.filter((u) => u.account_status === "suspended").length;

  function statusBadge(status: ReportStatus) {
    if (status === "open") return <span className="badge badge-danger">Open</span>;
    if (status === "under_review") return <span className="badge badge-warn">Under review</span>;
    if (status === "resolved") return <span className="badge badge-live">Resolved</span>;
    return <span className="badge badge-neutral">Dismissed</span>;
  }

  return (
    <div className="container-wide page-section">
      <div className={styles.headerRow}>
        <div>
          <span className="badge badge-accent" style={{ marginBottom: "8px" }}>
            <Shield size={13} /> {ROLE_LABELS[actorRole]}
          </span>
          <h1 className="text-page-title">Moderation &amp; Admin Console</h1>
          <p className="text-body text-secondary" style={{ margin: "4px 0 0" }}>
            Audited RBAC console for triaging reports, managing account standing, and reviewing immutable actions.
          </p>
        </div>
        <button type="button" className="btn btn-secondary btn-sm" onClick={loadData}>
          <RefreshCw size={15} /> Refresh
        </button>
      </div>

      <div className={styles.statsRow}>
        <div className={styles.statCard}>
          <span className="text-caption text-tertiary">Open Reports</span>
          <div className={styles.statValue}>{openReportCount}</div>
        </div>
        <div className={styles.statCard}>
          <span className="text-caption text-tertiary">Suspended Accounts</span>
          <div className={styles.statValue}>{suspendedCount}</div>
        </div>
        <div className={styles.statCard}>
          <span className="text-caption text-tertiary">Communities</span>
          <div className={styles.statValue}>{communities.length}</div>
        </div>
        <div className={styles.statCard}>
          <span className="text-caption text-tertiary">Audit Entries</span>
          <div className={styles.statValue}>{auditLogs.length}</div>
        </div>
      </div>

      {notice ? (
        <div className="banner banner-live" role="status" style={{ marginBottom: "16px" }}>
          {notice}
        </div>
      ) : null}
      {error ? (
        <div className="banner banner-danger" role="alert" style={{ marginBottom: "16px" }}>
          {error}
        </div>
      ) : null}

      <div className="tabs" role="tablist">
        <button
          type="button"
          role="tab"
          aria-selected={tab === "reports"}
          className={`tab ${tab === "reports" ? "tab-active" : ""}`}
          onClick={() => setTab("reports")}
        >
          <Flag size={15} /> Reports Queue ({openReportCount})
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "users"}
          className={`tab ${tab === "users" ? "tab-active" : ""}`}
          onClick={() => setTab("users")}
        >
          <Users size={15} /> Users ({users.length})
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "communities"}
          className={`tab ${tab === "communities" ? "tab-active" : ""}`}
          onClick={() => setTab("communities")}
        >
          <Archive size={15} /> Communities ({communities.length})
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "audit"}
          className={`tab ${tab === "audit" ? "tab-active" : ""}`}
          onClick={() => setTab("audit")}
        >
          <ClipboardList size={15} /> Audit Log
        </button>
      </div>

      <div style={{ marginTop: "20px" }}>
        {loading ? (
          <ListSkeleton rows={5} />
        ) : error && reports.length === 0 && users.length === 0 ? (
          <ErrorState description={error} onRetry={loadData} />
        ) : tab === "reports" ? (
          <>
            <div className={styles.filterRow}>
              <select
                className="select"
                style={{ maxWidth: "220px" }}
                value={reportStatusFilter}
                onChange={(e) => setReportStatusFilter(e.target.value)}
                aria-label="Filter reports by status"
              >
                <option value="open">Open</option>
                <option value="under_review">Under review</option>
                <option value="resolved">Resolved</option>
                <option value="dismissed">Dismissed</option>
                <option value="all">All statuses</option>
              </select>
            </div>

            {filteredReports.length === 0 ? (
              <EmptyState
                icon={<CheckCircle2 size={22} />}
                title="No reports in this queue"
                description="Everything matching this status filter has been triaged."
              />
            ) : (
              <div className="table-wrap">
                <table className="table">
                  <thead>
                    <tr>
                      <th>Status</th>
                      <th>Target</th>
                      <th>Reason</th>
                      <th>Reporter</th>
                      <th>Created</th>
                      <th>Actions</th>
                    </tr>
                  </thead>
                  <tbody>
                    {filteredReports.map((r) => (
                      <tr key={r.id}>
                        <td>{statusBadge(r.status)}</td>
                        <td>
                          <strong>{r.target_type}</strong>
                          <div className="mono text-tertiary">{r.target_id.slice(0, 8)}</div>
                        </td>
                        <td>
                          <div>{r.reason}</div>
                          {r.details ? (
                            <div className="text-caption text-secondary" style={{ maxWidth: "260px" }}>
                              {r.details}
                            </div>
                          ) : null}
                        </td>
                        <td>
                          {r.reporter?.display_name || "Member"}
                          <div className="text-caption text-tertiary">
                            {r.reporter?.username ? `@${r.reporter.username}` : r.reporter_id.slice(0, 8)}
                          </div>
                        </td>
                        <td className="text-caption text-tertiary">
                          {new Date(r.created_at).toLocaleString()}
                        </td>
                        <td>
                          <div className={styles.actionRow}>
                            {r.status === "open" ? (
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                onClick={() =>
                                  setPendingAction({
                                    action: "assign_report",
                                    title: "Claim report for review",
                                    subtitle: "Moves this report to Under Review under your account.",
                                    reportId: r.id,
                                  })
                                }
                              >
                                Assign
                              </button>
                            ) : null}
                            {r.status === "open" || r.status === "under_review" ? (
                              <>
                                <button
                                  type="button"
                                  className="btn btn-primary btn-sm"
                                  onClick={() =>
                                    setPendingAction({
                                      action: "resolve_report",
                                      title: "Resolve report",
                                      subtitle: "Provide a concise resolution note for the audit log.",
                                      reportId: r.id,
                                    })
                                  }
                                >
                                  Resolve
                                </button>
                                <button
                                  type="button"
                                  className="btn btn-ghost btn-sm"
                                  onClick={() =>
                                    setPendingAction({
                                      action: "dismiss_report",
                                      title: "Dismiss report",
                                      subtitle: "Document why no violation occurred.",
                                      reportId: r.id,
                                    })
                                  }
                                >
                                  <XCircle size={14} /> Dismiss
                                </button>
                              </>
                            ) : null}
                          </div>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </>
        ) : null}

        {tab === "users" ? (
          <>
            <div className={styles.filterRow}>
              <input
                type="search"
                className="input"
                style={{ maxWidth: "320px" }}
                value={userSearch}
                onChange={(e) => setUserSearch(e.target.value)}
                placeholder="Search by display name, username, or ID…"
              />
            </div>

            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>Member</th>
                    <th>Role</th>
                    <th>Standing</th>
                    <th>Suspended Until</th>
                    <th>Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {filteredUsers.map((u) => (
                    <tr key={u.id}>
                      <td>
                        <strong>{u.profiles?.display_name || "Member"}</strong>
                        <div className="mono text-tertiary">{u.id.slice(0, 8)}</div>
                      </td>
                      <td>
                        <span className="badge badge-neutral">
                          {ROLE_LABELS[u.platform_role] || u.platform_role}
                        </span>
                      </td>
                      <td>
                        <span
                          className={
                            u.account_status === "active"
                              ? "badge badge-live"
                              : u.account_status === "suspended"
                                ? "badge badge-danger"
                                : "badge badge-neutral"
                          }
                        >
                          {u.account_status}
                        </span>
                      </td>
                      <td className="text-caption text-tertiary">
                        {u.suspended_until
                          ? new Date(u.suspended_until).toLocaleString()
                          : "—"}
                      </td>
                      <td>
                        {u.account_status === "suspended" ? (
                          <button
                            type="button"
                            className="btn btn-secondary btn-sm"
                            onClick={() =>
                              setPendingAction({
                                action: "unsuspend_user",
                                title: "Restore user account",
                                subtitle: `Lifts suspension for ${u.profiles?.display_name || u.id.slice(0, 8)}.`,
                                targetUserId: u.id,
                              })
                            }
                          >
                            <RotateCcw size={14} /> Unsuspend
                          </button>
                        ) : u.account_status === "active" &&
                          u.platform_role !== "platform_admin" ? (
                          <button
                            type="button"
                            className="btn btn-danger-soft btn-sm"
                            onClick={() =>
                              setPendingAction({
                                action: "suspend_user",
                                title: "Suspend user account",
                                subtitle: `Temporarily suspends ${u.profiles?.display_name || u.id.slice(0, 8)} and removes them from live video rooms.`,
                                targetUserId: u.id,
                                danger: true,
                              })
                            }
                          >
                            Suspend
                          </button>
                        ) : (
                          <span className="text-caption text-tertiary">—</span>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </>
        ) : null}

        {tab === "communities" ? (
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>Community</th>
                  <th>Visibility</th>
                  <th>Language</th>
                  <th>Status</th>
                  <th>Actions</th>
                </tr>
              </thead>
              <tbody>
                {communities.map((c) => (
                  <tr key={c.id}>
                    <td>
                      <strong>{c.name}</strong>
                      <div className="mono text-tertiary">/{c.slug}</div>
                    </td>
                    <td>{c.visibility}</td>
                    <td>{c.primary_language}</td>
                    <td>
                      <span className={c.is_archived ? "badge badge-warn" : "badge badge-live"}>
                        {c.is_archived ? "Archived" : "Active"}
                      </span>
                    </td>
                    <td>
                      {c.is_archived ? (
                        <span className="text-caption text-tertiary">Archived</span>
                      ) : actorRole === "platform_admin" ? (
                        <button
                          type="button"
                          className="btn btn-danger-soft btn-sm"
                          onClick={() =>
                            setPendingAction({
                              action: "archive_community",
                              title: `Archive ${c.name}?`,
                              subtitle:
                                "Removes this community from public discovery and ends active rooms.",
                              targetCommunityId: c.id,
                              danger: true,
                            })
                          }
                        >
                          Archive
                        </button>
                      ) : (
                        <span className="text-caption text-tertiary">Admin only</span>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : null}

        {tab === "audit" ? (
          auditLogs.length === 0 ? (
            <EmptyState
              icon={<ClipboardList size={22} />}
              title="No audit events yet"
              description="Every moderation action executed via /api/moderation/action or room controls is immutably logged here."
            />
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>Audit ID</th>
                    <th>Action</th>
                    <th>Actor</th>
                    <th>Reason</th>
                    <th>Timestamp</th>
                  </tr>
                </thead>
                <tbody>
                  {auditLogs.map((a) => (
                    <tr key={a.id}>
                      <td className="mono text-tertiary">{a.id.slice(0, 8)}</td>
                      <td>
                        <span className="badge badge-neutral">{a.action_type}</span>
                      </td>
                      <td>{a.actor?.display_name || a.actor_id.slice(0, 8)}</td>
                      <td style={{ maxWidth: "340px" }}>{a.reason}</td>
                      <td className="text-caption text-tertiary">
                        {new Date(a.created_at).toLocaleString()}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )
        ) : null}
      </div>

      <ConfirmModal
        open={Boolean(pendingAction)}
        title={pendingAction?.title || "Confirm moderation action"}
        subtitle={pendingAction?.subtitle}
        confirmLabel="Execute action"
        danger={pendingAction?.danger}
        busy={submitting}
        onConfirm={executeModerationAction}
        onClose={() => {
          setPendingAction(null);
          setReason("");
        }}
      >
        <div style={{ display: "flex", flexDirection: "column", gap: "12px" }}>
          {pendingAction?.action === "suspend_user" ? (
            <div className="field">
              <label htmlFor="mod-duration" className="label">
                Suspension duration (hours)
              </label>
              <input
                id="mod-duration"
                type="number"
                min={1}
                max={8760}
                className="input"
                value={durationHours}
                onChange={(e) => setDurationHours(Number(e.target.value))}
              />
            </div>
          ) : null}

          <div className="field">
            <label htmlFor="mod-reason" className="label">
              Required audit reason (min 5 chars)
            </label>
            <textarea
              id="mod-reason"
              className="textarea"
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              placeholder="Document the factual basis for this moderation decision."
              required
            />
          </div>
        </div>
      </ConfirmModal>
    </div>
  );
}
