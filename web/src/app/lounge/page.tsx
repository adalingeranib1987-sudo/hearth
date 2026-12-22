"use client";

import {
  ArrowRight,
  Compass,
  Globe,
  Radio,
  RefreshCw,
  ShieldCheck,
  Users,
} from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { ListSkeleton } from "@/components/Skeleton";
import { EmptyState, ErrorState, SetupRequiredState } from "@/components/StateViews";
import { SUPPORTED_LANGUAGES } from "@/lib/constants";
import { isSupabaseClientConfigured } from "@/lib/env";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type { LiveRoomMatch, Topic } from "@/lib/types";
import styles from "./lounge.module.css";

export default function LiveLoungePage() {
  const router = useRouter();
  const configured = isSupabaseClientConfigured();

  const [loading, setLoading] = useState(configured);
  const [matching, setMatching] = useState(false);
  const [joiningRoomId, setJoiningRoomId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const [topics, setTopics] = useState<Topic[]>([]);
  const [selectedTopicIds, setSelectedTopicIds] = useState<string[]>([]);
  const [language, setLanguage] = useState<string>("");
  const [matches, setMatches] = useState<LiveRoomMatch[]>([]);
  const [isSignedIn, setIsSignedIn] = useState(false);

  const runMatch = useCallback(
    async (topicIds: string[], lang: string) => {
      const supabase = createSupabaseBrowserClient();
      if (!supabase) return;
      setMatching(true);
      setError(null);
      try {
        const { data, error: rpcErr } = await supabase.rpc("find_matching_rooms", {
          p_topic_ids: topicIds.length > 0 ? topicIds : null,
          p_language: lang || null,
          p_exclude_room_id: null,
          p_limit: 12,
        });
        if (rpcErr) throw rpcErr;
        setMatches((data as LiveRoomMatch[]) ?? []);
      } catch (err) {
        setError(
          err instanceof Error
            ? err.message
            : "Could not load matching live rooms.",
        );
      } finally {
        setMatching(false);
      }
    },
    [],
  );

  useEffect(() => {
    if (!configured) return;
    let active = true;
    async function init() {
      const supabase = createSupabaseBrowserClient();
      if (!supabase) return;
      setLoading(true);
      setError(null);
      try {
        const {
          data: { user },
        } = await supabase.auth.getUser();
        if (!active) return;

        if (!user) {
          setIsSignedIn(false);
          setLoading(false);
          return;
        }
        setIsSignedIn(true);

        const [{ data: topicRows }, { data: myInterests }, { data: profile }] =
          await Promise.all([
            supabase
              .from("topics")
              .select("*")
              .eq("is_active", true)
              .order("category")
              .order("name"),
            supabase
              .from("user_interests")
              .select("topic_id")
              .eq("user_id", user.id),
            supabase
              .from("profiles")
              .select("languages")
              .eq("user_id", user.id)
              .maybeSingle(),
          ]);

        if (!active) return;
        const loadedTopics = (topicRows as Topic[]) ?? [];
        const savedIds = (myInterests ?? []).map(
          (row) => (row as { topic_id: string }).topic_id,
        );
        const primaryLang = Array.isArray(profile?.languages)
          ? (profile.languages[0] as string) || ""
          : "";

        setTopics(loadedTopics);
        setSelectedTopicIds(savedIds);
        setLanguage(primaryLang);
        await runMatch(savedIds, primaryLang);
      } catch (err) {
        if (!active) return;
        setError(
          err instanceof Error ? err.message : "Could not initialize Live Lounge.",
        );
      } finally {
        if (active) setLoading(false);
      }
    }
    init();
    return () => {
      active = false;
    };
  }, [configured, runMatch]);

  function toggleTopic(topicId: string) {
    const next = selectedTopicIds.includes(topicId)
      ? selectedTopicIds.filter((id) => id !== topicId)
      : [...selectedTopicIds, topicId];
    setSelectedTopicIds(next);
    void runMatch(next, language);
  }

  async function handleEnterRoom(match: LiveRoomMatch) {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setJoiningRoomId(match.room_id);
    setError(null);
    try {
      // Public communities allow instant one-tap join before entering the safe pre-join lobby
      if (!match.is_member && match.community_visibility === "public") {
        const { error: joinErr } = await supabase.rpc("join_community", {
          p_community_id: match.community_id,
        });
        if (joinErr) throw joinErr;
      }
      router.push(`/rooms/${match.room_id}`);
    } catch (err) {
      setError(
        err instanceof Error
          ? err.message
          : "Unable to join that room's community right now.",
      );
      setJoiningRoomId(null);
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
          description="The Interest-Matched Live Lounge queries live moderated community rooms via Supabase's find_matching_rooms RPC and opens them in a server-authorized LiveKit lobby."
        />
      </div>
    );
  }

  if (loading) {
    return (
      <div className={styles.wrap}>
        <ListSkeleton rows={4} />
      </div>
    );
  }

  if (!isSignedIn) {
    return (
      <div className="container-form page-section">
        <EmptyState
          title="Sign in to enter the Live Lounge"
          description="Unlike anonymous stranger apps, Hearth verifies every account before matching you to live, moderated interest rooms."
          action={
            <Link href="/auth?next=/lounge" className="btn btn-primary">
              Sign in or create account
            </Link>
          }
        />
      </div>
    );
  }

  const bestMatch = matches[0] ?? null;

  return (
    <div className={styles.wrap}>
      <section className={styles.hero} aria-labelledby="lounge-heading">
        <div className={styles.heroBody}>
          <div style={{ display: "flex", alignItems: "center", gap: "8px" }}>
            <span className="badge badge-live">
              <Radio size={13} /> Interest-matched lounge
            </span>
          </div>
          <h1 id="lounge-heading" className="text-page-title">
            Jump into a live room that fits your interests
          </h1>
          <p className="text-body text-secondary" style={{ margin: 0 }}>
            Fast tag-based matching inspired by classic instant video chat — rebuilt
            with community moderation, LiveKit SFU privacy, and a camera-off lobby.
          </p>
          <div className={styles.heroActions}>
            <button
              type="button"
              className="btn btn-primary"
              disabled={!bestMatch || joiningRoomId !== null}
              onClick={() => bestMatch && handleEnterRoom(bestMatch)}
            >
              <span>
                {bestMatch
                  ? joiningRoomId === bestMatch.room_id
                    ? "Opening lobby…"
                    : `Join best match: ${bestMatch.room_title}`
                  : "No live rooms matching right now"}
              </span>
              {bestMatch ? <ArrowRight size={16} /> : null}
            </button>
            <button
              type="button"
              className="btn btn-secondary"
              disabled={matching}
              onClick={() => runMatch(selectedTopicIds, language)}
            >
              <RefreshCw size={15} />
              <span>{matching ? "Refreshing…" : "Refresh matches"}</span>
            </button>
          </div>
        </div>

        <aside className={styles.safetyBox}>
          <div className={styles.safetyTitle}>
            <ShieldCheck size={16} /> How Hearth protects you
          </div>
          <span>
            No random anonymous exposure. Rooms exclude banned communities, locked
            rooms, and blocked hosts, and every lobby starts with your mic and
            camera turned <strong>off</strong>.
          </span>
        </aside>
      </section>

      <section className={styles.filterPanel} aria-label="Match preferences">
        <div className={styles.filterHeader}>
          <div>
            <h2 className="text-card-title">Your interests &amp; language</h2>
            <p className="text-caption text-secondary" style={{ margin: 0 }}>
              Toggle tags to re-rank live conversations immediately.
            </p>
          </div>
          <div style={{ display: "flex", alignItems: "center", gap: "8px" }}>
            <Globe size={16} aria-hidden="true" />
            <label htmlFor="lounge-lang" className="sr-only">
              Preferred language
            </label>
            <select
              id="lounge-lang"
              className="select"
              style={{ minWidth: "150px" }}
              value={language}
              onChange={(e) => {
                const next = e.target.value;
                setLanguage(next);
                void runMatch(selectedTopicIds, next);
              }}
            >
              <option value="">Any language</option>
              {SUPPORTED_LANGUAGES.map((l) => (
                <option key={l.code} value={l.code}>
                  {l.label}
                </option>
              ))}
            </select>
          </div>
        </div>

        <div className={styles.chips}>
          {topics.map((topic) => {
            const active = selectedTopicIds.includes(topic.id);
            return (
              <button
                key={topic.id}
                type="button"
                aria-pressed={active}
                className={`${styles.chip} ${active ? styles.chipActive : ""}`}
                onClick={() => toggleTopic(topic.id)}
              >
                {topic.name}
              </button>
            );
          })}
        </div>
      </section>

      {error ? (
        <ErrorState
          title="Could not load live matches"
          description={error}
          onRetry={() => runMatch(selectedTopicIds, language)}
        />
      ) : matching ? (
        <ListSkeleton rows={3} />
      ) : matches.length === 0 ? (
        <EmptyState
          title="It’s quiet in the lounge right now"
          description="Try selecting more interests or changing your language filter — or open one of your communities and start a live room."
          action={
            <div style={{ display: "flex", gap: "10px", flexWrap: "wrap", justifyContent: "center" }}>
              <Link href="/communities" className="btn btn-primary">
                Start a room in my community
              </Link>
              <Link href="/discover" className="btn btn-secondary">
                <Compass size={15} /> Discover communities
              </Link>
            </div>
          }
        />
      ) : (
        <section className={styles.grid} aria-label="Matching live rooms">
          {matches.map((match) => (
            <article key={match.room_id} className={styles.card}>
              <div className={styles.cardTop}>
                <span className="badge badge-live">
                  <Radio size={12} /> Live
                </span>
                <span className="badge badge-neutral">
                  {match.match_score > 0 ? `${match.match_score} pts match` : "Open room"}
                </span>
              </div>

              <div>
                <h3 className="text-card-title">{match.room_title}</h3>
                <p className="text-caption text-secondary" style={{ margin: "4px 0 0" }}>
                  in <strong>{match.community_name}</strong>
                </p>
                {match.room_description ? (
                  <p className="text-body text-secondary" style={{ margin: "8px 0 0", fontSize: "0.875rem" }}>
                    {match.room_description}
                  </p>
                ) : null}
              </div>

              {match.matched_topics.length > 0 ? (
                <div className={styles.chips}>
                  {match.matched_topics.map((name) => (
                    <span key={name} className="badge badge-accent">
                      {name}
                    </span>
                  ))}
                </div>
              ) : null}

              <div className={styles.metaRow}>
                <span style={{ display: "inline-flex", alignItems: "center", gap: "4px" }}>
                  <Users size={14} /> {match.active_participants}/{match.max_participants} in room
                </span>
                <span>{match.primary_language.toUpperCase()}</span>
                {match.is_member ? <span>Joined</span> : <span>Public preview</span>}
              </div>

              <div className={styles.cardFooter}>
                <Link
                  href={`/communities/${match.community_slug}`}
                  className="btn btn-ghost btn-sm"
                >
                  View community
                </Link>
                <button
                  type="button"
                  className="btn btn-primary btn-sm"
                  disabled={joiningRoomId !== null}
                  onClick={() => handleEnterRoom(match)}
                >
                  {joiningRoomId === match.room_id ? "Opening…" : "Enter lobby"}
                </button>
              </div>
            </article>
          ))}
        </section>
      )}
    </div>
  );
}
