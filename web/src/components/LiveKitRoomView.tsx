"use client";

import {
  LiveKitRoom,
  RoomAudioRenderer,
  VideoTrack,
  useConnectionState,
  useLocalParticipant,
  useParticipants,
  useTracks,
} from "@livekit/components-react";
import { ConnectionState, Track } from "livekit-client";
import {
  Lock,
  MessageSquare,
  Mic,
  MicOff,
  PhoneOff,
  Send,
  Shield,
  SkipForward,
  Unlock,
  UserMinus,
  Users,
  Video,
  VideoOff,
  VolumeX,
  Wifi,
  WifiOff,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { ConfirmModal } from "./ConfirmModal";
import { getInitials } from "@/lib/security";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type { RoomParticipantRole } from "@/lib/types";
import styles from "@/app/rooms/[roomId]/room.module.css";

interface RoomChatMessage {
  id: string;
  author_id: string | null;
  author_name: string;
  body: string;
  created_at: string;
}

interface LiveKitRoomViewProps {
  roomId: string;
  communityId: string;
  roomTitle: string;
  serverUrl: string;
  token: string;
  initialMicOn: boolean;
  initialCameraOn: boolean;
  role: RoomParticipantRole;
  isLocked: boolean;
  onLeave: () => void;
  onNextRoom: () => void;
  onLockChange: (locked: boolean) => void;
  onRoomEnded: () => void;
}

function InnerRoomUI({
  roomId,
  communityId,
  roomTitle,
  role,
  isLocked,
  onLeave,
  onNextRoom,
  onLockChange,
  onRoomEnded,
}: Omit<
  LiveKitRoomViewProps,
  "serverUrl" | "token" | "initialMicOn" | "initialCameraOn"
>) {
  const connectionState = useConnectionState();
  const participants = useParticipants();
  const { localParticipant, isMicrophoneEnabled, isCameraEnabled } =
    useLocalParticipant();
  const cameraTracks = useTracks([Track.Source.Camera], {
    onlySubscribed: false,
  });

  // Split-screen side panel opens to live room chat by default on desktop (best of Omegle UX)
  const [panelTab, setPanelTab] = useState<"chat" | "roster" | null>("chat");
  const [controlBusy, setControlBusy] = useState(false);
  const [controlNotice, setControlNotice] = useState<string | null>(null);
  const [controlError, setControlError] = useState<string | null>(null);
  const [confirmEnd, setConfirmEnd] = useState(false);

  // Real-time room-scoped chat state (Supabase messages filtered by room_id)
  const [messages, setMessages] = useState<RoomChatMessage[]>([]);
  const [chatInput, setChatInput] = useState("");
  const [chatSending, setChatSending] = useState(false);
  const [chatError, setChatError] = useState<string | null>(null);
  const chatScrollRef = useRef<HTMLDivElement | null>(null);

  const isMod = role === "host" || role === "moderator";

  const loadMessages = useCallback(async () => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    const { data, error } = await supabase
      .from("messages")
      .select("id, author_id, body, created_at")
      .eq("room_id", roomId)
      .is("deleted_at", null)
      .order("created_at", { ascending: true })
      .limit(80);
    if (error || !data) return;

    const authorIds = Array.from(
      new Set(
        data
          .map((m) => m.author_id as string | null)
          .filter((id): id is string => Boolean(id)),
      ),
    );
    const nameMap = new Map<string, string>();
    if (authorIds.length > 0) {
      const { data: profiles } = await supabase
        .from("profiles")
        .select("user_id, display_name")
        .in("user_id", authorIds);
      for (const p of profiles ?? []) {
        nameMap.set(p.user_id as string, p.display_name as string);
      }
    }

    setMessages(
      data.map((m) => ({
        id: m.id as string,
        author_id: m.author_id as string | null,
        author_name: m.author_id ? nameMap.get(m.author_id as string) || "Member" : "Deleted User",
        body: m.body as string,
        created_at: m.created_at as string,
      })),
    );
  }, [roomId]);

  useEffect(() => {
    void loadMessages();
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    const channel = supabase
      .channel(`room-chat:${roomId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "messages",
          filter: `room_id=eq.${roomId}`,
        },
        () => {
          void loadMessages();
        },
      )
      .subscribe();

    return () => {
      void supabase.removeChannel(channel);
    };
  }, [roomId, loadMessages]);

  useEffect(() => {
    if (chatScrollRef.current && panelTab === "chat") {
      chatScrollRef.current.scrollTop = chatScrollRef.current.scrollHeight;
    }
  }, [messages, panelTab]);

  async function handleSendChat(e: React.FormEvent) {
    e.preventDefault();
    const text = chatInput.trim();
    if (!text) return;
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setChatSending(true);
    setChatError(null);
    try {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!user) throw new Error("Sign in required to send messages.");
      const { error } = await supabase.from("messages").insert({
        community_id: communityId,
        room_id: roomId,
        author_id: user.id,
        body: text,
      });
      if (error) throw error;
      setChatInput("");
      await loadMessages();
    } catch (err) {
      setChatError(err instanceof Error ? err.message : "Message could not be sent.");
    } finally {
      setChatSending(false);
    }
  }

  async function toggleMic() {
    try {
      await localParticipant.setMicrophoneEnabled(!isMicrophoneEnabled);
    } catch {
      setControlError("Could not toggle microphone. Check browser permissions.");
    }
  }

  async function toggleCamera() {
    try {
      await localParticipant.setCameraEnabled(!isCameraEnabled);
    } catch {
      setControlError("Could not toggle camera. Check browser permissions.");
    }
  }

  async function runRoomControl(
    action:
      | "mute_participant"
      | "remove_participant"
      | "lock_room"
      | "unlock_room"
      | "end_room",
    targetUserId?: string,
  ) {
    setControlBusy(true);
    setControlError(null);
    setControlNotice(null);
    try {
      const res = await fetch(`/api/rooms/${roomId}/control`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          action,
          ...(targetUserId ? { targetUserId } : {}),
        }),
      });
      const json = await res.json();
      if (!res.ok) {
        setControlError(json?.error?.message || "Moderation action failed.");
        return;
      }

      if (action === "lock_room") {
        onLockChange(true);
        setControlNotice("Room locked. Only moderators can join now.");
      } else if (action === "unlock_room") {
        onLockChange(false);
        setControlNotice("Room unlocked for active community members.");
      } else if (action === "mute_participant") {
        setControlNotice("Participant muted.");
      } else if (action === "remove_participant") {
        setControlNotice("Participant removed from room.");
      } else if (action === "end_room") {
        setConfirmEnd(false);
        onRoomEnded();
      }
    } catch {
      setControlError("Could not reach room control server.");
    } finally {
      setControlBusy(false);
    }
  }

  const isReconnecting = connectionState === ConnectionState.Reconnecting;
  const isConnected = connectionState === ConnectionState.Connected;

  return (
    <div className={styles.roomShell}>
      <RoomAudioRenderer />

      <header className={styles.roomHeader}>
        <div style={{ display: "flex", alignItems: "center", gap: "10px", flexWrap: "wrap" }}>
          <span className={isConnected ? "badge badge-live" : "badge badge-warn"}>
            {isConnected ? <Wifi size={13} /> : <WifiOff size={13} />}
            {connectionState}
          </span>
          <h1 className="text-card-title">{roomTitle}</h1>
          {isLocked ? (
            <span className="badge badge-warn">
              <Lock size={12} /> Locked
            </span>
          ) : null}
          {isMod ? (
            <span className="badge badge-accent">
              <Shield size={12} /> {role === "host" ? "Host" : "Moderator"}
            </span>
          ) : null}
        </div>

        <div style={{ display: "flex", alignItems: "center", gap: "8px", flexWrap: "wrap" }}>
          {isMod ? (
            <>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                disabled={controlBusy}
                onClick={() =>
                  runRoomControl(isLocked ? "unlock_room" : "lock_room")
                }
              >
                {isLocked ? <Unlock size={14} /> : <Lock size={14} />}
                {isLocked ? "Unlock" : "Lock"}
              </button>
              <button
                type="button"
                className="btn btn-danger-soft btn-sm"
                disabled={controlBusy}
                onClick={() => setConfirmEnd(true)}
              >
                End room
              </button>
            </>
          ) : null}
        </div>
      </header>

      {isReconnecting ? (
        <div className="banner banner-warn" style={{ borderRadius: 0 }} role="status">
          Connection interrupted — attempting to reconnect automatically…
        </div>
      ) : null}

      {controlError ? (
        <div className="banner banner-danger" style={{ borderRadius: 0 }} role="alert">
          {controlError}
        </div>
      ) : null}

      {controlNotice ? (
        <div className="banner banner-live" style={{ borderRadius: 0 }} role="status">
          {controlNotice}
        </div>
      ) : null}

      <div
        className={`${styles.roomMain} ${panelTab ? styles.roomMainWithDrawer : ""}`}
      >
        <section className={styles.videoGrid} aria-label="Video participants">
          {participants.map((p) => {
            const camTrack = cameraTracks.find(
              (t) =>
                t.participant.identity === p.identity &&
                t.publication?.isSubscribed !== false &&
                !t.publication?.isMuted &&
                t.publication?.track,
            );
            const displayName = p.name || p.identity.slice(0, 8);
            const isSpeaking = p.isSpeaking;
            const isMuted = !p.isMicrophoneEnabled;

            return (
              <div
                key={p.identity}
                className={`${styles.tile} ${isSpeaking ? styles.tileSpeaking : ""}`}
              >
                {camTrack ? (
                  <VideoTrack trackRef={camTrack} className={styles.tileMedia} />
                ) : (
                  <div className={styles.tileAvatar} aria-hidden="true">
                    {getInitials(displayName)}
                  </div>
                )}

                <div className={styles.tileOverlay}>
                  <span className={styles.tileName}>
                    {isMuted ? <MicOff size={13} aria-label="Muted" /> : <Mic size={13} />}
                    <span>
                      {displayName}
                      {p.isLocal ? " (You)" : ""}
                    </span>
                  </span>
                </div>
              </div>
            );
          })}
        </section>

        {panelTab ? (
          <aside className={styles.drawer} aria-label="Room chat and participants">
            <div className={styles.panelTabs} role="tablist">
              <button
                type="button"
                role="tab"
                aria-selected={panelTab === "chat"}
                className={`${styles.panelTab} ${panelTab === "chat" ? styles.panelTabActive : ""}`}
                onClick={() => setPanelTab("chat")}
              >
                <MessageSquare size={14} /> Chat
              </button>
              <button
                type="button"
                role="tab"
                aria-selected={panelTab === "roster"}
                className={`${styles.panelTab} ${panelTab === "roster" ? styles.panelTabActive : ""}`}
                onClick={() => setPanelTab("roster")}
              >
                <Users size={14} /> Roster ({participants.length})
              </button>
            </div>

            {panelTab === "chat" ? (
              <>
                <div ref={chatScrollRef} className={styles.panelScroll}>
                  {messages.length === 0 ? (
                    <p className="text-caption text-tertiary" style={{ margin: "16px 0", textAlign: "center" }}>
                      No room messages yet. Say hello to start the side conversation.
                    </p>
                  ) : (
                    messages.map((m) => (
                      <div key={m.id} className={styles.chatMessage}>
                        <div className={styles.chatAuthor}>{m.author_name}</div>
                        <div>{m.body}</div>
                      </div>
                    ))
                  )}
                </div>
                {chatError ? (
                  <p className="text-caption" style={{ color: "var(--status-danger)", margin: 0 }}>
                    {chatError}
                  </p>
                ) : null}
                <form onSubmit={handleSendChat} className={styles.chatComposer}>
                  <label htmlFor="room-chat-input" className="sr-only">
                    Send a message to this room
                  </label>
                  <input
                    id="room-chat-input"
                    type="text"
                    className="input"
                    maxLength={2000}
                    placeholder="Message room…"
                    value={chatInput}
                    onChange={(e) => setChatInput(e.target.value)}
                  />
                  <button
                    type="submit"
                    className="btn btn-primary btn-icon"
                    aria-label="Send message"
                    disabled={chatSending || !chatInput.trim()}
                  >
                    <Send size={16} />
                  </button>
                </form>
              </>
            ) : (
              <div className={styles.panelScroll}>
                {participants.map((p) => {
                  const name = p.name || p.identity.slice(0, 8);
                  return (
                    <div key={p.identity} className={styles.rosterItem}>
                      <div style={{ minWidth: 0 }}>
                        <div style={{ fontSize: "0.875rem", fontWeight: 600 }}>
                          {name} {p.isLocal ? "(You)" : ""}
                        </div>
                        <div className="text-caption text-tertiary">
                          {p.isMicrophoneEnabled ? "Mic on" : "Muted"}
                        </div>
                      </div>
                      {isMod && !p.isLocal ? (
                        <div style={{ display: "flex", gap: "4px" }}>
                          <button
                            type="button"
                            className="btn btn-ghost btn-icon"
                            style={{ minWidth: "36px", minHeight: "36px" }}
                            title="Mute participant"
                            aria-label={`Mute ${name}`}
                            disabled={controlBusy}
                            onClick={() =>
                              runRoomControl("mute_participant", p.identity)
                            }
                          >
                            <VolumeX size={15} />
                          </button>
                          <button
                            type="button"
                            className="btn btn-danger-soft btn-icon"
                            style={{ minWidth: "36px", minHeight: "36px" }}
                            title="Remove participant"
                            aria-label={`Remove ${name}`}
                            disabled={controlBusy}
                            onClick={() =>
                              runRoomControl("remove_participant", p.identity)
                            }
                          >
                            <UserMinus size={15} />
                          </button>
                        </div>
                      ) : null}
                    </div>
                  );
                })}
              </div>
            )}
          </aside>
        ) : null}
      </div>

      <div className={styles.dock} role="toolbar" aria-label="Call controls">
        <button
          type="button"
          className={`btn ${isMicrophoneEnabled ? "btn-secondary" : styles.dockBtnOff}`}
          onClick={toggleMic}
          aria-pressed={isMicrophoneEnabled}
        >
          {isMicrophoneEnabled ? <Mic size={18} /> : <MicOff size={18} />}
          <span>{isMicrophoneEnabled ? "Mute" : "Unmute"}</span>
        </button>

        <button
          type="button"
          className={`btn ${isCameraEnabled ? "btn-secondary" : styles.dockBtnOff}`}
          onClick={toggleCamera}
          aria-pressed={isCameraEnabled}
        >
          {isCameraEnabled ? <Video size={18} /> : <VideoOff size={18} />}
          <span>{isCameraEnabled ? "Stop video" : "Start video"}</span>
        </button>

        <button
          type="button"
          className={`btn ${panelTab === "chat" ? "btn-primary" : "btn-secondary"}`}
          onClick={() => setPanelTab((cur) => (cur === "chat" ? null : "chat"))}
          aria-pressed={panelTab === "chat"}
        >
          <MessageSquare size={18} />
          <span>Chat</span>
        </button>

        <button
          type="button"
          className={`btn ${panelTab === "roster" ? "btn-primary" : "btn-secondary"}`}
          onClick={() => setPanelTab((cur) => (cur === "roster" ? null : "roster"))}
          aria-pressed={panelTab === "roster"}
        >
          <Users size={18} />
          <span>Roster ({participants.length})</span>
        </button>

        <button
          type="button"
          className="btn btn-secondary"
          onClick={onNextRoom}
          title="Leave this room and open the next interest-matched lobby"
        >
          <SkipForward size={18} />
          <span>Next room</span>
        </button>

        <button type="button" className="btn btn-danger" onClick={onLeave}>
          <PhoneOff size={18} />
          <span>Leave</span>
        </button>
      </div>

      <ConfirmModal
        open={confirmEnd}
        title="End this room for everyone?"
        subtitle="All participants will be disconnected and this room cannot be reopened."
        confirmLabel="End room"
        danger
        busy={controlBusy}
        onConfirm={() => runRoomControl("end_room")}
        onClose={() => setConfirmEnd(false)}
      />
    </div>
  );
}

export function LiveKitRoomView(props: LiveKitRoomViewProps) {
  return (
    <LiveKitRoom
      serverUrl={props.serverUrl}
      token={props.token}
      connect
      audio={props.initialMicOn}
      video={props.initialCameraOn}
      onDisconnected={props.onLeave}
      options={{
        adaptiveStream: true,
        dynacast: true,
      }}
    >
      <InnerRoomUI
        roomId={props.roomId}
        communityId={props.communityId}
        roomTitle={props.roomTitle}
        role={props.role}
        isLocked={props.isLocked}
        onLeave={props.onLeave}
        onNextRoom={props.onNextRoom}
        onLockChange={props.onLockChange}
        onRoomEnded={props.onRoomEnded}
      />
    </LiveKitRoom>
  );
}
