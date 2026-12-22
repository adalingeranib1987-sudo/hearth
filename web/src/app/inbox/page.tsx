"use client";

import { Bell, Check, CheckCheck, Handshake, Trash2, X } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { ListSkeleton } from "@/components/Skeleton";
import { EmptyState, ErrorState, SetupRequiredState } from "@/components/StateViews";
import { isSupabaseClientConfigured } from "@/lib/env";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type { Connection, Invitation, NotificationItem } from "@/lib/types";
import styles from "./inbox.module.css";

export default function InboxPage() {
  const router = useRouter();
  const configured = isSupabaseClientConfigured();

  const [tab, setTab] = useState<"invitations" | "notifications">("invitations");
  const [loading, setLoading] = useState(configured);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [userId, setUserId] = useState<string | null>(null);

  const [invitations, setInvitations] = useState<Invitation[]>([]);
  const [connections, setConnections] = useState<Connection[]>([]);
  const [notifications, setNotifications] = useState<NotificationItem[]>([]);

  const loadInbox = useCallback(async () => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setLoading(true);
    setError(null);
    try {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!user) {
        router.push("/auth?next=/inbox");
        return;
      }
      setUserId(user.id);

      const [invRes, connRes, notifRes] = await Promise.all([
        supabase
          .from("invitations")
          .select("*, community:communities(id, slug, name), room:rooms(id, title)")
          .or(`inviter_id.eq.${user.id},invitee_id.eq.${user.id}`)
          .order("created_at", { ascending: false }),
        supabase
          .from("connections")
          .select("*")
          .or(`user_a.eq.${user.id},user_b.eq.${user.id}`),
        supabase
          .from("notifications")
          .select("*")
          .eq("user_id", user.id)
          .order("created_at", { ascending: false })
          .limit(50),
      ]);

      const invRows = (!invRes.error && invRes.data ? invRes.data : []) as unknown as Invitation[];
      const connRows = (!connRes.error && connRes.data ? connRes.data : []) as Array<{
        user_a: string;
        user_b: string;
        created_at: string;
      }>;

      const profileIds = Array.from(
        new Set([
          ...invRows.flatMap((i) => [i.inviter_id, i.invitee_id]),
          ...connRows.map((c) => (c.user_a === user.id ? c.user_b : c.user_a)),
        ]),
      ).filter(Boolean);

      const pMap = new Map<
        string,
        {
          user_id: string;
          display_name: string;
          username: string | null;
          avatar_url: string | null;
          bio: string;
        }
      >();
      if (profileIds.length > 0) {
        const { data: peerProfiles } = await supabase
          .from("profiles")
          .select("user_id, display_name, username, avatar_url, bio")
          .in("user_id", profileIds);
        for (const p of peerProfiles || []) {
          pMap.set(p.user_id as string, {
            user_id: p.user_id as string,
            display_name: (p.display_name as string) || "Member",
            username: (p.username as string | null) ?? null,
            avatar_url: (p.avatar_url as string | null) ?? null,
            bio: (p.bio as string) || "",
          });
        }
      }

      if (!invRes.error && invRes.data) {
        setInvitations(
          invRows.map((inv) => ({
            ...inv,
            inviter: pMap.get(inv.inviter_id),
            invitee: pMap.get(inv.invitee_id),
          })),
        );
      }
      if (!notifRes.error && notifRes.data) {
        setNotifications(notifRes.data as NotificationItem[]);
      }

      if (!connRes.error && connRows.length > 0) {
        setConnections(
          connRows.map((c) => ({
            ...c,
            peer: pMap.get(c.user_a === user.id ? c.user_b : c.user_a),
          })) as Connection[],
        );
      } else {
        setConnections([]);
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load your inbox.");
    } finally {
      setLoading(false);
    }
  }, [router]);

  useEffect(() => {
    if (configured) loadInbox();
  }, [configured, loadInbox]);

  async function respondInvitation(
    invitationId: string,
    decision: "accept" | "decline" | "revoke",
  ) {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setError(null);
    const { error: rpcErr } = await supabase.rpc("respond_invitation", {
      p_invitation_id: invitationId,
      p_decision: decision,
    });
    if (rpcErr) {
      setError(rpcErr.message);
      return;
    }
    setNotice(
      decision === "accept"
        ? "Invitation accepted."
        : decision === "decline"
          ? "Invitation declined."
          : "Invitation revoked.",
    );
    await loadInbox();
  }

  async function removeConnection(conn: Connection) {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    const { error: delErr } = await supabase
      .from("connections")
      .delete()
      .eq("user_a", conn.user_a)
      .eq("user_b", conn.user_b);
    if (delErr) {
      setError(delErr.message);
      return;
    }
    setConnections((prev) =>
      prev.filter((c) => !(c.user_a === conn.user_a && c.user_b === conn.user_b)),
    );
  }

  async function markNotificationRead(id: string) {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    const now = new Date().toISOString();
    await supabase.from("notifications").update({ read_at: now }).eq("id", id);
    setNotifications((prev) =>
      prev.map((n) => (n.id === id ? { ...n, read_at: now } : n)),
    );
  }

  async function markAllRead() {
    const supabase = createSupabaseBrowserClient();
    if (!supabase || !userId) return;
    const now = new Date().toISOString();
    await supabase
      .from("notifications")
      .update({ read_at: now })
      .eq("user_id", userId)
      .is("read_at", null);
    setNotifications((prev) => prev.map((n) => ({ ...n, read_at: n.read_at || now })));
  }

  if (!configured) {
    return (
      <div className="container page-section">
        <SetupRequiredState
          service="Supabase"
          description="Invitations, consent-based connections, and notifications load directly from PostgreSQL."
        />
      </div>
    );
  }

  const unreadCount = notifications.filter((n) => !n.read_at).length;

  return (
    <div className="container page-section">
      <div style={{ marginBottom: "20px" }}>
        <h1 className="text-page-title">Inbox</h1>
        <p className="text-body text-secondary" style={{ margin: "6px 0 0" }}>
          Consent-based invitations, accepted connections, and community updates.
        </p>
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
          aria-selected={tab === "invitations"}
          className={`tab ${tab === "invitations" ? "tab-active" : ""}`}
          onClick={() => setTab("invitations")}
        >
          <Handshake size={16} /> Invitations &amp; Connections ({connections.length})
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "notifications"}
          className={`tab ${tab === "notifications" ? "tab-active" : ""}`}
          onClick={() => setTab("notifications")}
        >
          <Bell size={16} /> Notifications ({unreadCount})
        </button>
      </div>

      {loading ? (
        <div style={{ marginTop: "20px" }}>
          <ListSkeleton rows={4} />
        </div>
      ) : error && invitations.length === 0 && notifications.length === 0 ? (
        <div style={{ marginTop: "20px" }}>
          <ErrorState description={error} onRetry={loadInbox} />
        </div>
      ) : tab === "invitations" ? (
        <div>
          <h2 className={styles.sectionTitle}>Invitations ({invitations.length})</h2>
          {invitations.length === 0 ? (
            <EmptyState
              icon={<Handshake size={22} />}
              title="No invitations yet"
              description="When you invite someone to connect or receive a community/room invite, it appears here."
              action={
                <Link href="/discover" className="btn btn-secondary">
                  Browse communities
                </Link>
              }
            />
          ) : (
            <div className={styles.list}>
              {invitations.map((inv) => {
                const isIncoming = inv.invitee_id === userId;
                const otherName = isIncoming
                  ? inv.inviter?.display_name || "Member"
                  : inv.invitee?.display_name || "Member";

                return (
                  <article key={inv.id} className={styles.item}>
                    <div className={styles.itemBody}>
                      <div style={{ display: "flex", gap: "8px", alignItems: "center", marginBottom: "4px" }}>
                        <span className="badge badge-neutral">{inv.type}</span>
                        <span
                          className={
                            inv.status === "accepted"
                              ? "badge badge-live"
                              : inv.status === "pending"
                                ? "badge badge-warn"
                                : "badge badge-neutral"
                          }
                        >
                          {inv.status}
                        </span>
                      </div>
                      <strong style={{ fontSize: "0.9375rem" }}>
                        {isIncoming ? `From ${otherName}` : `Sent to ${otherName}`}
                      </strong>
                      {inv.community?.name ? (
                        <span className="text-caption text-secondary">
                          {" "}
                          · {inv.community.name}
                        </span>
                      ) : null}
                      {inv.message ? (
                        <p className="text-caption text-secondary" style={{ margin: "4px 0 0" }}>
                          {inv.message}
                        </p>
                      ) : null}
                    </div>

                    {inv.status === "pending" ? (
                      <div className={styles.actions}>
                        {isIncoming ? (
                          <>
                            <button
                              type="button"
                              className="btn btn-primary btn-sm"
                              onClick={() => respondInvitation(inv.id, "accept")}
                            >
                              <Check size={14} /> Accept
                            </button>
                            <button
                              type="button"
                              className="btn btn-secondary btn-sm"
                              onClick={() => respondInvitation(inv.id, "decline")}
                            >
                              <X size={14} /> Decline
                            </button>
                          </>
                        ) : (
                          <button
                            type="button"
                            className="btn btn-danger-soft btn-sm"
                            onClick={() => respondInvitation(inv.id, "revoke")}
                          >
                            Revoke
                          </button>
                        )}
                      </div>
                    ) : null}
                  </article>
                );
              })}
            </div>
          )}

          <h2 className={styles.sectionTitle}>
            Accepted Connections ({connections.length})
          </h2>
          {connections.length === 0 ? (
            <p className="text-caption text-tertiary">
              Mutual connections appear here once an invitation is accepted.
            </p>
          ) : (
            <div className={styles.list}>
              {connections.map((c) => {
                const name = c.peer?.display_name || "Hearth Member";
                return (
                  <article key={`${c.user_a}-${c.user_b}`} className={styles.item}>
                    <div className={styles.itemBody}>
                      <strong>{name}</strong>
                      {c.peer?.username ? (
                        <span className="text-caption text-tertiary">
                          {" "}
                          @{c.peer.username}
                        </span>
                      ) : null}
                      {c.peer?.bio ? (
                        <p className="text-caption text-secondary" style={{ margin: "4px 0 0" }}>
                          {c.peer.bio}
                        </p>
                      ) : null}
                    </div>
                    <button
                      type="button"
                      className="btn btn-ghost btn-sm"
                      onClick={() => removeConnection(c)}
                    >
                      <Trash2 size={14} /> Remove
                    </button>
                  </article>
                );
              })}
            </div>
          )}
        </div>
      ) : (
        <div style={{ marginTop: "20px" }}>
          {unreadCount > 0 ? (
            <div style={{ display: "flex", justifyContent: "flex-end", marginBottom: "12px" }}>
              <button type="button" className="btn btn-secondary btn-sm" onClick={markAllRead}>
                <CheckCheck size={15} /> Mark all read
              </button>
            </div>
          ) : null}
          {notifications.length === 0 ? (
            <EmptyState
              icon={<Bell size={22} />}
              title="All caught up"
              description="No notifications right now."
            />
          ) : (
            <div className={styles.list}>
              {notifications.map((n) => {
                const route =
                  n.data && typeof n.data.route === "string" ? n.data.route : null;
                return (
                  <article
                    key={n.id}
                    className={`${styles.item} ${!n.read_at ? styles.itemUnread : ""}`}
                  >
                    <div className={styles.itemBody}>
                      <strong>{n.title}</strong>
                      <p className="text-caption text-secondary" style={{ margin: "4px 0 0" }}>
                        {n.body}
                      </p>
                      <span className="text-caption text-tertiary">
                        {new Date(n.created_at).toLocaleString()}
                      </span>
                    </div>
                    <div className={styles.actions}>
                      {route ? (
                        <Link
                          href={route}
                          className="btn btn-secondary btn-sm"
                          onClick={() => !n.read_at && markNotificationRead(n.id)}
                        >
                          Open
                        </Link>
                      ) : null}
                      {!n.read_at ? (
                        <button
                          type="button"
                          className="btn btn-ghost btn-sm"
                          onClick={() => markNotificationRead(n.id)}
                        >
                          Mark read
                        </button>
                      ) : null}
                    </div>
                  </article>
                );
              })}
            </div>
          )}
        </div>
      )}
    </div>
  );
}
