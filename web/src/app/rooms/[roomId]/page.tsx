"use client";

import {
  AlertTriangle,
  ArrowLeft,
  Mic,
  MicOff,
  ShieldCheck,
  Video,
  VideoOff,
} from "lucide-react";
import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useCallback, useEffect, useRef, useState } from "react";
import { LiveKitRoomView } from "@/components/LiveKitRoomView";
import { ListSkeleton } from "@/components/Skeleton";
import { ErrorState, SetupRequiredState } from "@/components/StateViews";
import { isSupabaseClientConfigured } from "@/lib/env";
import { extractErrorMessage } from "@/lib/errors";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type { LiveKitTokenResponse, Room } from "@/lib/types";
import styles from "./room.module.css";

export default function VideoRoomPage() {
  const params = useParams<{ roomId: string }>();
  const roomId = params.roomId;
  const router = useRouter();
  const configured = isSupabaseClientConfigured();

  const [loading, setLoading] = useState(configured);
  const [error, setError] = useState<string | null>(null);
  const [room, setRoom] = useState<Room | null>(null);

  // Pre-join lobby: ALWAYS defaults mic & camera OFF for privacy
  const [micOn, setMicOn] = useState(false);
  const [cameraOn, setCameraOn] = useState(false);
  const [permError, setPermError] = useState<string | null>(null);
  const previewVideoRef = useRef<HTMLVideoElement | null>(null);
  const previewStreamRef = useRef<MediaStream | null>(null);

  // Connection state after calling POST /api/livekit/token
  const [joining, setJoining] = useState(false);
  const [joinError, setJoinError] = useState<string | null>(null);
  const [session, setSession] = useState<LiveKitTokenResponse | null>(null);
  const [blockedWarnings, setBlockedWarnings] = useState<
    LiveKitTokenResponse["blockedParticipantWarnings"]
  >([]);
  const [roomEnded, setRoomEnded] = useState(false);

  const stopPreviewStream = useCallback(() => {
    if (previewStreamRef.current) {
      for (const track of previewStreamRef.current.getTracks()) {
        track.stop();
      }
      previewStreamRef.current = null;
    }
    if (previewVideoRef.current) {
      previewVideoRef.current.srcObject = null;
    }
  }, []);

  useEffect(() => {
    return () => {
      stopPreviewStream();
    };
  }, [stopPreviewStream]);

  const loadRoom = useCallback(async () => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setLoading(true);
    setError(null);
    try {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!user) {
        router.push(`/auth?next=/rooms/${roomId}`);
        return;
      }

      const { data, error: roomErr } = await supabase
        .from("rooms")
        .select(
          "*, community:communities(id, slug, name, guidelines_text, guidelines_version)",
        )
        .eq("id", roomId)
        .maybeSingle();

      if (roomErr) throw roomErr;
      if (!data) {
        setError("Room not found or active community membership is required.");
        return;
      }

      setRoom(data as unknown as Room);
      if (data.status === "ended") {
        setRoomEnded(true);
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load video room.");
    } finally {
      setLoading(false);
    }
  }, [roomId, router]);

  useEffect(() => {
    if (configured) loadRoom();
  }, [configured, loadRoom]);

  async function toggleLobbyCamera() {
    setPermError(null);
    if (cameraOn) {
      stopPreviewStream();
      setCameraOn(false);
      return;
    }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ video: true });
      previewStreamRef.current = stream;
      if (previewVideoRef.current) {
        previewVideoRef.current.srcObject = stream;
      }
      setCameraOn(true);
    } catch {
      setPermError(
        "Camera permission was denied or no camera is available. You can still join audio-only.",
      );
      setCameraOn(false);
    }
  }

  async function toggleLobbyMic() {
    setPermError(null);
    if (micOn) {
      setMicOn(false);
      return;
    }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      for (const t of stream.getTracks()) t.stop();
      setMicOn(true);
    } catch {
      setPermError("Microphone permission was denied. You can join as a listener.");
      setMicOn(false);
    }
  }

  async function handleJoinRoom() {
    setJoining(true);
    setJoinError(null);
    try {
      const res = await fetch("/api/livekit/token", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ roomId }),
      });

      const payload = await res.json();
      if (!res.ok) {
        const msg = extractErrorMessage(
          payload,
          "Unable to authorize video room entry.",
        );
        setJoinError(msg);
        return;
      }

      const tokenData = payload as LiveKitTokenResponse;
      stopPreviewStream();
      setBlockedWarnings(tokenData.blockedParticipantWarnings || []);
      setSession(tokenData);
    } catch {
      setJoinError("Network error while requesting room token. Please retry.");
    } finally {
      setJoining(false);
    }
  }

  if (!configured) {
    return (
      <div className="container-form page-section">
        <SetupRequiredState
          service="Supabase & LiveKit"
          missingKeys={[
            "NEXT_PUBLIC_SUPABASE_URL",
            "NEXT_PUBLIC_SUPABASE_ANON_KEY",
            "LIVEKIT_URL",
            "LIVEKIT_API_KEY",
            "LIVEKIT_API_SECRET",
          ]}
          description="Moderated video rooms verify community membership in Supabase and mint short-lived LiveKit WebRTC JWTs on the server. No mock video streams are rendered."
        />
      </div>
    );
  }

  if (loading) {
    return (
      <div className="container-form page-section">
        <ListSkeleton rows={4} />
      </div>
    );
  }

  if (roomEnded) {
    return (
      <div className="container-form page-section">
        <ErrorState
          title="This room has ended"
          description="The host or moderator closed this session. Return to the community hub to join another room or start a discussion."
          action={
            <Link
              href={room?.community?.slug ? `/communities/${room.community.slug}` : "/communities"}
              className="btn btn-primary"
            >
              Back to community
            </Link>
          }
        />
      </div>
    );
  }

  if (error || !room) {
    return (
      <div className="container-form page-section">
        <ErrorState
          title="Room unavailable"
          description={error || "You may need to join this community first."}
          onRetry={loadRoom}
          action={
            <Link href="/discover" className="btn btn-primary">
              Browse communities
            </Link>
          }
        />
      </div>
    );
  }

  if (session) {
    return (
      <>
        {blockedWarnings.length > 0 ? (
          <div className="banner banner-warn" role="alert" style={{ borderRadius: 0 }}>
            <AlertTriangle size={16} />
            <span>{blockedWarnings[0]?.message}</span>
          </div>
        ) : null}
        <LiveKitRoomView
          roomId={room.id}
          communityId={room.community_id}
          roomTitle={room.title}
          serverUrl={session.url}
          token={session.token}
          initialMicOn={micOn}
          initialCameraOn={cameraOn}
          role={session.role}
          isLocked={room.is_locked}
          onLockChange={(locked) => setRoom((r) => (r ? { ...r, is_locked: locked } : r))}
          onNextRoom={async () => {
            setSession(null);
            const supabase = createSupabaseBrowserClient();
            if (supabase) {
              const { data } = await supabase.rpc("find_matching_rooms", {
                p_topic_ids: null,
                p_language: null,
                p_exclude_room_id: room.id,
                p_limit: 1,
              });
              const next = Array.isArray(data) && data.length > 0 ? data[0] : null;
              if (next && typeof next.room_id === "string") {
                if (!next.is_member && next.community_visibility === "public") {
                  await supabase.rpc("join_community", {
                    p_community_id: next.community_id,
                  });
                }
                router.push(`/rooms/${next.room_id}`);
                return;
              }
            }
            router.push("/lounge");
          }}
          onLeave={() => {
            setSession(null);
            router.push(
              room.community?.slug
                ? `/communities/${room.community.slug}`
                : "/communities",
            );
          }}
          onRoomEnded={() => {
            setSession(null);
            setRoomEnded(true);
          }}
        />
      </>
    );
  }

  return (
    <div className={styles.lobbyWrap}>
      <div className={styles.previewCard}>
        <div className={styles.previewViewport}>
          {cameraOn ? (
            <video
              ref={previewVideoRef}
              autoPlay
              playsInline
              muted
              className={styles.previewVideo}
            />
          ) : (
            <>
              <VideoOff size={32} style={{ opacity: 0.7 }} />
              <span className="text-caption" style={{ color: "#ABA59B" }}>
                Camera is off (default for your privacy)
              </span>
            </>
          )}
        </div>

        <div className={styles.previewControls}>
          <button
            type="button"
            className={`btn ${micOn ? "btn-secondary" : styles.dockBtnOff}`}
            onClick={toggleLobbyMic}
            aria-pressed={micOn}
          >
            {micOn ? <Mic size={18} /> : <MicOff size={18} />}
            <span>{micOn ? "Mic ready" : "Mic off"}</span>
          </button>

          <button
            type="button"
            className={`btn ${cameraOn ? "btn-secondary" : styles.dockBtnOff}`}
            onClick={toggleLobbyCamera}
            aria-pressed={cameraOn}
          >
            {cameraOn ? <Video size={18} /> : <VideoOff size={18} />}
            <span>{cameraOn ? "Camera ready" : "Camera off"}</span>
          </button>
        </div>
      </div>

      <div className={styles.joinPanel}>
        <Link
          href={room.community?.slug ? `/communities/${room.community.slug}` : "/communities"}
          className="text-caption text-secondary"
          style={{ display: "inline-flex", alignItems: "center", gap: "6px" }}
        >
          <ArrowLeft size={14} /> {room.community?.name || "Back to community"}
        </Link>

        <div>
          <div style={{ display: "flex", gap: "8px", marginBottom: "8px" }}>
            <span className={room.status === "live" ? "badge badge-live" : "badge badge-neutral"}>
              {room.status}
            </span>
            {room.is_locked ? <span className="badge badge-warn">Locked</span> : null}
          </div>
          <h1 className="text-page-title">{room.title}</h1>
          {room.description ? (
            <p className="text-body text-secondary" style={{ margin: "8px 0 0" }}>
              {room.description}
            </p>
          ) : null}
        </div>

        {permError ? (
          <div className="banner banner-warn" role="status">
            <span>{permError}</span>
          </div>
        ) : null}

        {joinError ? (
          <div className="banner banner-danger" role="alert">
            <span>{joinError}</span>
          </div>
        ) : null}

        <div className={styles.guidelinesReminder}>
          <div style={{ display: "flex", alignItems: "center", gap: "6px", fontWeight: 600, marginBottom: "4px", color: "var(--text-primary)" }}>
            <ShieldCheck size={15} /> Community Guidelines Reminder
          </div>
          Be respectful, stay on-topic, and never record or share participants without explicit consent. Hosts can mute or remove disruptive attendees.
        </div>

        <button
          type="button"
          className="btn btn-primary"
          disabled={joining}
          onClick={handleJoinRoom}
        >
          {joining ? "Authorizing & joining…" : "Join room"}
        </button>
      </div>
    </div>
  );
}
