"use client";

import {
  Ban,
  Flag,
  Lock,
  MessageSquare,
  Plus,
  Reply,
  Send,
  ShieldCheck,
  Trash2,
  UserPlus,
  Users,
  Video,
} from "lucide-react";
import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { ConfirmModal } from "@/components/ConfirmModal";
import { ReportModal } from "@/components/ReportModal";
import { ListSkeleton } from "@/components/Skeleton";
import { EmptyState, ErrorState, SetupRequiredState } from "@/components/StateViews";
import {
  CANONICAL_PLATFORM_GUIDELINES,
  LANGUAGE_MAP,
  ROLE_LABELS,
} from "@/lib/constants";
import { isSupabaseClientConfigured } from "@/lib/env";
import { getInitials } from "@/lib/security";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type {
  Community,
  CommunityMembership,
  Message,
  ReportTargetType,
  Room,
} from "@/lib/types";
import { createRoomSchema, messageBodySchema } from "@/lib/validation";
import styles from "./community.module.css";

type HubTab = "rooms" | "discussion" | "members" | "guidelines";

export default function CommunityHubPage() {
  const params = useParams<{ slug: string }>();
  const slug = params.slug;
  const router = useRouter();
  const configured = isSupabaseClientConfigured();

  const [tab, setTab] = useState<HubTab>("rooms");
  const [loading, setLoading] = useState(configured);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const [currentUserId, setCurrentUserId] = useState<string | null>(null);
  const [community, setCommunity] = useState<Community | null>(null);
  const [myMembership, setMyMembership] = useState<CommunityMembership | null>(null);
  const [rooms, setRooms] = useState<Room[]>([]);
  const [messages, setMessages] = useState<Message[]>([]);
  const [members, setMembers] = useState<CommunityMembership[]>([]);

  // Create room form
  const [showCreateRoom, setShowCreateRoom] = useState(false);
  const [roomTitle, setRoomTitle] = useState("");
  const [roomDesc, setRoomDesc] = useState("");
  const [roomMax, setRoomMax] = useState(12);
  const [creatingRoom, setCreatingRoom] = useState(false);

  // Chat composer
  const [chatText, setChatText] = useState("");
  const [replyTo, setReplyTo] = useState<Message | null>(null);
  const [sendingMsg, setSendingMsg] = useState(false);

  // Report & Block modals
  const [reportTarget, setReportTarget] = useState<{
    type: ReportTargetType;
    id: string;
    label: string;
  } | null>(null);
  const [blockTarget, setBlockTarget] = useState<{
    id: string;
    name: string;
  } | null>(null);
  const [blocking, setBlocking] = useState(false);

  const loadHub = useCallback(async () => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    setLoading(true);
    setError(null);
    try {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      setCurrentUserId(user?.id ?? null);

      const { data: commData, error: commErr } = await supabase
        .from("communities")
        .select("*")
        .eq("slug", slug)
        .maybeSingle();

      if (commErr) throw commErr;
      if (!commData) {
        setError("Community not found or you do not have access to view it.");
        setCommunity(null);
        return;
      }

      const comm = commData as Community;
      setCommunity(comm);
      setRoomMax(comm.max_room_size || 12);

      if (user) {
        const { data: mem } = await supabase
          .from("community_memberships")
          .select("*")
          .eq("community_id", comm.id)
          .eq("user_id", user.id)
          .maybeSingle();
        setMyMembership((mem as CommunityMembership) || null);
      }

      const [roomsRes, msgsRes, memsRes] = await Promise.all([
        supabase
          .from("rooms")
          .select("*")
          .eq("community_id", comm.id)
          .neq("status", "ended")
          .order("status", { ascending: true })
          .order("created_at", { ascending: false }),
        supabase
          .from("messages")
          .select("*")
          .eq("community_id", comm.id)
          .is("room_id", null)
          .order("created_at", { ascending: true })
          .limit(80),
        supabase
          .from("community_memberships")
          .select("*")
          .eq("community_id", comm.id)
          .eq("status", "active")
          .order("joined_at", { ascending: true }),
      ]);

      const rawMsgs = (!msgsRes.error && msgsRes.data ? msgsRes.data : []) as unknown as Message[];
      const rawMems = (!memsRes.error && memsRes.data ? memsRes.data : []) as unknown as CommunityMembership[];
      const profileIds = Array.from(
        new Set([
          ...rawMsgs.map((m) => m.author_id),
          ...rawMems.map((m) => m.user_id),
        ]),
      ).filter(Boolean);

      const pMap = new Map<
        string,
        {
          user_id: string;
          display_name: string;
          username: string | null;
          avatar_url: string | null;
          languages: string[];
        }
      >();
      if (profileIds.length > 0) {
        const { data: profs } = await supabase
          .from("profiles")
          .select("user_id, display_name, username, avatar_url, languages")
          .in("user_id", profileIds);
        for (const p of profs || []) {
          pMap.set(p.user_id as string, {
            user_id: p.user_id as string,
            display_name: (p.display_name as string) || "Member",
            username: (p.username as string | null) ?? null,
            avatar_url: (p.avatar_url as string | null) ?? null,
            languages: Array.isArray(p.languages) ? (p.languages as string[]) : [],
          });
        }
      }

      if (!roomsRes.error && roomsRes.data) setRooms(roomsRes.data as Room[]);
      if (!msgsRes.error && msgsRes.data) {
        setMessages(
          rawMsgs.map((m) => ({
            ...m,
            author: pMap.get(m.author_id),
          })),
        );
      }
      if (!memsRes.error && memsRes.data) {
        setMembers(
          rawMems.map((m) => ({
            ...m,
            profile: pMap.get(m.user_id),
          })),
        );
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load community hub.");
    } finally {
      setLoading(false);
    }
  }, [slug]);

  useEffect(() => {
    if (configured) loadHub();
  }, [configured, loadHub]);

  // Real-time discussion subscription
  useEffect(() => {
    if (!configured || !community) return;
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    const channel = supabase
      .channel(`community-messages-${community.id}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "messages",
          filter: `community_id=eq.${community.id}`,
        },
        async () => {
          const { data } = await supabase
            .from("messages")
            .select("*")
            .eq("community_id", community.id)
            .is("room_id", null)
            .order("created_at", { ascending: true })
            .limit(80);
          if (data) {
            const rawMsgs = data as unknown as Message[];
            const authorIds = Array.from(
              new Set(rawMsgs.map((m) => m.author_id)),
            ).filter(Boolean);
            const authorMap = new Map<
              string,
              {
                user_id: string;
                display_name: string;
                username: string | null;
                avatar_url: string | null;
              }
            >();
            if (authorIds.length > 0) {
              const { data: profs } = await supabase
                .from("profiles")
                .select("user_id, display_name, username, avatar_url")
                .in("user_id", authorIds);
              for (const p of profs || []) {
                authorMap.set(p.user_id as string, {
                  user_id: p.user_id as string,
                  display_name: (p.display_name as string) || "Member",
                  username: (p.username as string | null) ?? null,
                  avatar_url: (p.avatar_url as string | null) ?? null,
                });
              }
            }
            setMessages(
              rawMsgs.map((m) => ({
                ...m,
                author: authorMap.get(m.author_id),
              })),
            );
          }
        },
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [configured, community]);

  const isMember = myMembership?.status === "active";
  const isMod =
    isMember && (myMembership?.role === "owner" || myMembership?.role === "moderator");

  async function handleJoin() {
    if (!community) return;
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    if (!currentUserId) {
      router.push(`/auth?next=/communities/${slug}`);
      return;
    }
    setError(null);
    const { error: rpcErr } = await supabase.rpc("join_community", {
      p_community_id: community.id,
    });
    if (rpcErr) {
      setError(rpcErr.message);
      return;
    }
    setNotice(
      community.visibility === "request_to_join"
        ? "Join request submitted for moderator approval."
        : "Welcome! You are now a member of this community.",
    );
    await loadHub();
  }

  async function handleCreateRoom(e: React.FormEvent) {
    e.preventDefault();
    if (!community || !currentUserId) return;
    setError(null);

    const parsed = createRoomSchema.safeParse({
      title: roomTitle,
      description: roomDesc.trim() || undefined,
      max_participants: Number(roomMax),
      start_immediately: true,
    });
    if (!parsed.success) {
      setError(parsed.error.issues[0]?.message || "Invalid room details.");
      return;
    }

    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setCreatingRoom(true);
    try {
      const roomUuid = crypto.randomUUID();
      const { error: insertErr } = await supabase.from("rooms").insert({
        id: roomUuid,
        community_id: community.id,
        host_id: currentUserId,
        title: parsed.data.title,
        description: parsed.data.description ?? "",
        livekit_room_name: `hearth-${roomUuid}`,
        status: "live",
        is_locked: false,
        max_participants: parsed.data.max_participants,
        started_at: new Date().toISOString(),
      });
      if (insertErr) {
        setError(insertErr.message);
        return;
      }
      setRoomTitle("");
      setRoomDesc("");
      setShowCreateRoom(false);
      await loadHub();
    } finally {
      setCreatingRoom(false);
    }
  }

  async function handleSendMessage(e: React.FormEvent) {
    e.preventDefault();
    if (!community || !currentUserId) return;
    const parsed = messageBodySchema.safeParse(chatText);
    if (!parsed.success) {
      setError(parsed.error.issues[0]?.message || "Message cannot be empty.");
      return;
    }

    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setSendingMsg(true);
    setError(null);
    try {
      const { error: insertErr } = await supabase.from("messages").insert({
        community_id: community.id,
        room_id: null,
        author_id: currentUserId,
        reply_to_id: replyTo?.id ?? null,
        body: parsed.data,
      });
      if (insertErr) {
        setError(insertErr.message);
        return;
      }
      setChatText("");
      setReplyTo(null);
    } finally {
      setSendingMsg(false);
    }
  }

  async function handleDeleteMessage(messageId: string) {
    const supabase = createSupabaseBrowserClient();
    if (!supabase || !currentUserId) return;
    const { error: delErr } = await supabase
      .from("messages")
      .update({ deleted_at: new Date().toISOString(), deleted_by: currentUserId })
      .eq("id", messageId);
    if (delErr) {
      setError(delErr.message);
      return;
    }
    setMessages((prev) =>
      prev.map((m) =>
        m.id === messageId ? { ...m, deleted_at: new Date().toISOString() } : m,
      ),
    );
  }

  async function handleInviteConnection(inviteeId: string, name: string) {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setError(null);
    const { error: rpcErr } = await supabase.rpc("send_invitation", {
      p_invitee_id: inviteeId,
      p_type: "connection",
      p_community_id: null,
      p_room_id: null,
      p_message: `Would love to connect from ${community?.name || "Hearth"}.`,
    });
    if (rpcErr) {
      setError(rpcErr.message);
      return;
    }
    setNotice(`Connection invitation sent to ${name}.`);
  }

  async function handleConfirmBlock() {
    if (!blockTarget || !currentUserId) return;
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setBlocking(true);
    try {
      const { error: blkErr } = await supabase.from("blocks").insert({
        blocker_id: currentUserId,
        blocked_id: blockTarget.id,
        reason: "Blocked from community hub",
      });
      if (blkErr) {
        setError(blkErr.message);
        return;
      }
      setNotice(`${blockTarget.name} has been blocked. They can no longer invite or message you.`);
      setBlockTarget(null);
      await loadHub();
    } finally {
      setBlocking(false);
    }
  }

  if (!configured) {
    return (
      <div className="container page-section">
        <SetupRequiredState
          service="Supabase"
          description="Community hubs, real-time text discussions, member rosters, and moderated video rooms require Supabase."
        />
      </div>
    );
  }

  if (loading) {
    return (
      <div className="container page-section">
        <ListSkeleton rows={5} />
      </div>
    );
  }

  if (!community) {
    return (
      <div className="container page-section">
        <ErrorState
          title="Community unavailable"
          description={error || "We could not find this community."}
          onRetry={loadHub}
          action={
            <Link href="/discover" className="btn btn-primary">
              Browse communities
            </Link>
          }
        />
      </div>
    );
  }

  const msgMap = new Map(messages.map((m) => [m.id, m]));

  return (
    <div className="container page-section">
      <div className={styles.hero}>
        <div>
          <div className={styles.heroMeta}>
            <span className="badge badge-neutral">
              {LANGUAGE_MAP[community.primary_language] || community.primary_language}
            </span>
            <span className="badge badge-neutral">
              {community.visibility === "public"
                ? "Public"
                : community.visibility === "request_to_join"
                  ? "Request to join"
                  : "Invite only"}
            </span>
            {isMember ? (
              <span className="badge badge-live">
                {ROLE_LABELS[myMembership?.role || "member"]}
              </span>
            ) : myMembership?.status === "pending" ? (
              <span className="badge badge-warn">Join request pending</span>
            ) : null}
          </div>
          <h1 className="text-page-title">{community.name}</h1>
          <p className="text-body text-secondary" style={{ margin: "8px 0 0", maxWidth: "680px" }}>
            {community.description}
          </p>
        </div>

        <div className={styles.heroActions}>
          {!isMember && myMembership?.status !== "pending" ? (
            <button type="button" className="btn btn-primary" onClick={handleJoin}>
              {community.visibility === "request_to_join" ? "Request to join" : "Join community"}
            </button>
          ) : null}
          <button
            type="button"
            className="btn btn-ghost btn-sm"
            onClick={() =>
              setReportTarget({
                type: "community",
                id: community.id,
                label: community.name,
              })
            }
          >
            <Flag size={15} />
            Report
          </button>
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

      <div className="tabs" role="tablist" aria-label="Community sections">
        <button
          type="button"
          role="tab"
          aria-selected={tab === "rooms"}
          className={`tab ${tab === "rooms" ? "tab-active" : ""}`}
          onClick={() => setTab("rooms")}
        >
          <Video size={16} /> Rooms ({rooms.length})
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "discussion"}
          className={`tab ${tab === "discussion" ? "tab-active" : ""}`}
          onClick={() => setTab("discussion")}
        >
          <MessageSquare size={16} /> Discussion
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "members"}
          className={`tab ${tab === "members" ? "tab-active" : ""}`}
          onClick={() => setTab("members")}
        >
          <Users size={16} /> Members ({members.length})
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "guidelines"}
          className={`tab ${tab === "guidelines" ? "tab-active" : ""}`}
          onClick={() => setTab("guidelines")}
        >
          <ShieldCheck size={16} /> Guidelines
        </button>
      </div>

      <div className={styles.panel}>
        {tab === "rooms" ? (
          <div>
            {isMember ? (
              <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "16px", flexWrap: "wrap", gap: "10px" }}>
                <h2 className="text-section-title">Video rooms</h2>
                <button
                  type="button"
                  className="btn btn-primary btn-sm"
                  onClick={() => setShowCreateRoom((v) => !v)}
                >
                  <Plus size={15} />
                  {showCreateRoom ? "Cancel" : "Start a room"}
                </button>
              </div>
            ) : null}

            {showCreateRoom ? (
              <form onSubmit={handleCreateRoom} className={styles.createRoomForm}>
                <h3 className="text-card-title">Open a moderated video room</h3>
                <div className="field">
                  <label htmlFor="r-title" className="label">
                    Room title
                  </label>
                  <input
                    id="r-title"
                    className="input"
                    value={roomTitle}
                    onChange={(e) => setRoomTitle(e.target.value)}
                    placeholder="Evening Check-in & Reading Notes"
                    required
                  />
                </div>
                <div className="field">
                  <label htmlFor="r-desc" className="label">
                    Topic prompt (optional)
                  </label>
                  <input
                    id="r-desc"
                    className="input"
                    value={roomDesc}
                    onChange={(e) => setRoomDesc(e.target.value)}
                    placeholder="What will this session focus on?"
                  />
                </div>
                <div className="field" style={{ maxWidth: "180px" }}>
                  <label htmlFor="r-max" className="label">
                    Max participants
                  </label>
                  <input
                    id="r-max"
                    type="number"
                    min={2}
                    max={50}
                    className="input"
                    value={roomMax}
                    onChange={(e) => setRoomMax(Number(e.target.value))}
                  />
                </div>
                <div style={{ display: "flex", gap: "8px", justifyContent: "flex-end" }}>
                  <button type="submit" className="btn btn-primary btn-sm" disabled={creatingRoom}>
                    {creatingRoom ? "Opening…" : "Open live room"}
                  </button>
                </div>
              </form>
            ) : null}

            {rooms.length === 0 ? (
              <EmptyState
                icon={<Video size={22} />}
                title="No active rooms right now"
                description={
                  isMember
                    ? "Start a moderated group room whenever you’re ready to talk."
                    : "Join this community to view and enter moderated video rooms."
                }
                action={
                  isMember ? (
                    <button
                      type="button"
                      className="btn btn-primary"
                      onClick={() => setShowCreateRoom(true)}
                    >
                      Start a room
                    </button>
                  ) : undefined
                }
              />
            ) : (
              <div className={styles.roomList}>
                {rooms.map((room) => (
                  <article key={room.id} className={styles.roomCard}>
                    <div>
                      <div style={{ display: "flex", alignItems: "center", gap: "8px", marginBottom: "4px" }}>
                        {room.status === "live" ? (
                          <span className="badge badge-live">
                            <span className="live-dot" aria-hidden="true" /> Live
                          </span>
                        ) : (
                          <span className="badge badge-neutral">{room.status}</span>
                        )}
                        {room.is_locked ? (
                          <span className="badge badge-warn">
                            <Lock size={12} /> Locked
                          </span>
                        ) : null}
                        <span className="text-caption text-tertiary">
                          Cap {room.max_participants}
                        </span>
                      </div>
                      <h3 className="text-card-title">{room.title}</h3>
                      {room.description ? (
                        <p className="text-caption text-secondary" style={{ margin: "4px 0 0" }}>
                          {room.description}
                        </p>
                      ) : null}
                    </div>
                    <Link href={`/rooms/${room.id}`} className="btn btn-primary btn-sm">
                      Enter lobby
                    </Link>
                  </article>
                ))}
              </div>
            )}
          </div>
        ) : null}

        {tab === "discussion" ? (
          isMember ? (
            <div className={styles.chatBox}>
              <div className={styles.messageFeed}>
                {messages.length === 0 ? (
                  <div style={{ padding: "24px", textAlign: "center", color: "var(--text-tertiary)" }}>
                    No messages yet. Start the conversation below.
                  </div>
                ) : (
                  messages.map((msg) => {
                    const parent = msg.reply_to_id ? msgMap.get(msg.reply_to_id) : undefined;
                    const authorName = msg.author?.display_name || "Member";
                    const canDelete = msg.author_id === currentUserId || isMod;

                    return (
                      <div key={msg.id} className={styles.messageItem}>
                        <div className="avatar avatar-sm" aria-hidden="true">
                          {msg.author?.avatar_url ? (
                            <img src={msg.author.avatar_url} alt="" />
                          ) : (
                            getInitials(authorName)
                          )}
                        </div>
                        <div className={styles.messageBodyWrap}>
                          <div className={styles.messageHeader}>
                            <strong style={{ fontSize: "0.875rem" }}>{authorName}</strong>
                            <span className="text-caption text-tertiary">
                              {new Date(msg.created_at).toLocaleTimeString([], {
                                hour: "2-digit",
                                minute: "2-digit",
                              })}
                            </span>
                          </div>
                          {parent ? (
                            <div className={styles.replyPreview}>
                              Replying to {parent.author?.display_name || "Member"}:{" "}
                              {parent.deleted_at ? "[deleted]" : parent.body.slice(0, 60)}
                            </div>
                          ) : null}
                          <p
                            className={styles.messageText}
                            style={
                              msg.deleted_at
                                ? { color: "var(--text-tertiary)", fontStyle: "italic" }
                                : undefined
                            }
                          >
                            {msg.deleted_at ? "This message was deleted." : msg.body}
                          </p>
                          {!msg.deleted_at ? (
                            <div className={styles.messageActions}>
                              <button
                                type="button"
                                className="btn btn-ghost btn-sm"
                                style={{ minHeight: "28px", padding: "0 8px", fontSize: "0.75rem" }}
                                onClick={() => setReplyTo(msg)}
                              >
                                <Reply size={12} /> Reply
                              </button>
                              {canDelete ? (
                                <button
                                  type="button"
                                  className="btn btn-ghost btn-sm"
                                  style={{ minHeight: "28px", padding: "0 8px", fontSize: "0.75rem" }}
                                  onClick={() => handleDeleteMessage(msg.id)}
                                >
                                  <Trash2 size={12} /> Delete
                                </button>
                              ) : (
                                <button
                                  type="button"
                                  className="btn btn-ghost btn-sm"
                                  style={{ minHeight: "28px", padding: "0 8px", fontSize: "0.75rem" }}
                                  onClick={() =>
                                    setReportTarget({
                                      type: "message",
                                      id: msg.id,
                                      label: `message by ${authorName}`,
                                    })
                                  }
                                >
                                  <Flag size={12} /> Report
                                </button>
                              )}
                            </div>
                          ) : null}
                        </div>
                      </div>
                    );
                  })
                )}
              </div>

              <form onSubmit={handleSendMessage} className={styles.composer}>
                {replyTo ? (
                  <div style={{ display: "flex", justifyContent: "space-between", fontSize: "0.75rem", color: "var(--text-secondary)" }}>
                    <span>Replying to {replyTo.author?.display_name || "Member"}</span>
                    <button
                      type="button"
                      onClick={() => setReplyTo(null)}
                      style={{ background: "none", border: "none", cursor: "pointer", color: "var(--accent-primary)" }}
                    >
                      Cancel
                    </button>
                  </div>
                ) : null}
                <div className={styles.composerRow}>
                  <input
                    className="input"
                    value={chatText}
                    onChange={(e) => setChatText(e.target.value)}
                    placeholder="Write a thoughtful message…"
                    maxLength={2000}
                    aria-label="Message text"
                  />
                  <button type="submit" className="btn btn-primary" disabled={sendingMsg}>
                    <Send size={16} />
                    Send
                  </button>
                </div>
              </form>
            </div>
          ) : (
            <EmptyState
              icon={<MessageSquare size={22} />}
              title="Members-only discussion"
              description="Join this community to read and participate in real-time text discussions."
              action={
                <button type="button" className="btn btn-primary" onClick={handleJoin}>
                  Join community
                </button>
              }
            />
          )
        ) : null}

        {tab === "members" ? (
          members.length === 0 ? (
            <EmptyState
              icon={<Users size={22} />}
              title="No members visible"
              description="Join this community to see the active member roster."
            />
          ) : (
            <div className={styles.memberGrid}>
              {members.map((m) => {
                const name = m.profile?.display_name || "Member";
                const username = m.profile?.username || "";
                const isSelf = m.user_id === currentUserId;
                return (
                  <article key={m.user_id} className={styles.memberCard}>
                    <div className={styles.memberTop}>
                      <div className="avatar" aria-hidden="true">
                        {m.profile?.avatar_url ? (
                          <img src={m.profile.avatar_url} alt="" />
                        ) : (
                          getInitials(name)
                        )}
                      </div>
                      <div style={{ minWidth: 0 }}>
                        <strong style={{ display: "block" }}>{name}</strong>
                        <span className="text-caption text-tertiary">
                          {username ? `@${username}` : ROLE_LABELS[m.role]}
                        </span>
                      </div>
                    </div>
                    <div>
                      <span className="badge badge-neutral">
                        {ROLE_LABELS[m.role] || m.role}
                      </span>
                    </div>
                    {!isSelf && currentUserId ? (
                      <div className={styles.memberActions}>
                        <button
                          type="button"
                          className="btn btn-secondary btn-sm"
                          onClick={() => handleInviteConnection(m.user_id, name)}
                        >
                          <UserPlus size={14} /> Connect
                        </button>
                        <button
                          type="button"
                          className="btn btn-ghost btn-sm"
                          onClick={() =>
                            setReportTarget({ type: "user", id: m.user_id, label: name })
                          }
                        >
                          <Flag size={14} /> Report
                        </button>
                        <button
                          type="button"
                          className="btn btn-danger-soft btn-sm"
                          onClick={() => setBlockTarget({ id: m.user_id, name })}
                        >
                          <Ban size={14} /> Block
                        </button>
                      </div>
                    ) : null}
                  </article>
                );
              })}
            </div>
          )
        ) : null}

        {tab === "guidelines" ? (
          <div className="card card-padded" style={{ display: "flex", flexDirection: "column", gap: "16px" }}>
            <h2 className="text-section-title">
              Community Guidelines (v{community.guidelines_version})
            </h2>
            {community.guidelines_text ? (
              <p className="text-body" style={{ margin: 0, whiteSpace: "pre-wrap" }}>
                {community.guidelines_text}
              </p>
            ) : (
              <p className="text-body text-secondary" style={{ margin: 0 }}>
                This community follows the standard Hearth Platform Community Guidelines.
              </p>
            )}
            <div style={{ borderTop: "1px solid var(--border-hairline)", paddingTop: "16px", display: "flex", flexDirection: "column", gap: "12px" }}>
              <strong className="text-card-title">Platform Baseline</strong>
              {CANONICAL_PLATFORM_GUIDELINES.sections.map((s) => (
                <div key={s.heading}>
                  <strong style={{ fontSize: "0.875rem" }}>{s.heading}</strong>
                  <p className="text-caption text-secondary" style={{ margin: "2px 0 0" }}>
                    {s.body}
                  </p>
                </div>
              ))}
            </div>
          </div>
        ) : null}
      </div>

      <ReportModal
        open={Boolean(reportTarget)}
        targetType={reportTarget?.type || "user"}
        targetId={reportTarget?.id || ""}
        targetLabel={reportTarget?.label}
        onClose={() => setReportTarget(null)}
      />

      <ConfirmModal
        open={Boolean(blockTarget)}
        title={`Block ${blockTarget?.name || "member"}?`}
        subtitle="Blocking is silent and bidirectional. They will no longer be able to invite, message, or appear unwarned in rooms with you."
        confirmLabel="Block member"
        danger
        busy={blocking}
        onConfirm={handleConfirmBlock}
        onClose={() => setBlockTarget(null)}
      />
    </div>
  );
}
