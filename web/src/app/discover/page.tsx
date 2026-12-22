"use client";

import { Plus, Search, Users } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { CardGridSkeleton } from "@/components/Skeleton";
import { EmptyState, ErrorState, SetupRequiredState } from "@/components/StateViews";
import { COVER_IMAGES, LANGUAGE_MAP, SUPPORTED_LANGUAGES } from "@/lib/constants";
import { isSupabaseClientConfigured } from "@/lib/env";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type { Community, Topic } from "@/lib/types";
import styles from "./discover.module.css";

interface DiscoverRow {
  id: string;
  slug: string;
  name: string;
  description: string;
  cover_url: string | null;
  primary_language: string;
  visibility: Community["visibility"];
  member_count?: number;
  live_room_count?: number;
}

export default function DiscoverPage() {
  const router = useRouter();
  const configured = isSupabaseClientConfigured();

  const [query, setQuery] = useState("");
  const [language, setLanguage] = useState("");
  const [topicId, setTopicId] = useState("");
  const [topics, setTopics] = useState<Topic[]>([]);
  const [communities, setCommunities] = useState<DiscoverRow[]>([]);
  const [loading, setLoading] = useState(configured);
  const [error, setError] = useState<string | null>(null);
  const [joiningId, setJoiningId] = useState<string | null>(null);
  const [feedback, setFeedback] = useState<string | null>(null);
  const [membershipMap, setMembershipMap] = useState<Record<string, string>>({});

  const loadCommunities = useCallback(async () => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    setLoading(true);
    setError(null);
    try {
      const [{ data: userData }, topicsRes] = await Promise.all([
        supabase.auth.getUser(),
        supabase
          .from("topics")
          .select("id, slug, name, category, description, icon, is_active")
          .eq("is_active", true)
          .order("name"),
      ]);

      if (!topicsRes.error && topicsRes.data) {
        setTopics(topicsRes.data as Topic[]);
      }

      // Load caller memberships so we can show Joined / Pending state honestly
      if (userData.user) {
        const { data: myMem } = await supabase
          .from("community_memberships")
          .select("community_id, status")
          .eq("user_id", userData.user.id);
        const map: Record<string, string> = {};
        for (const m of myMem || []) {
          map[m.community_id as string] = m.status as string;
        }
        setMembershipMap(map);
      }

      // Prefer discover_communities RPC (matches docs/04-API-SPECIFICATION.md)
      const { data: rpcData, error: rpcErr } = await supabase.rpc(
        "discover_communities",
        {
          p_query: query.trim() || null,
          p_language: language || null,
          p_topic_id: topicId || null,
          p_limit: 24,
          p_offset: 0,
        },
      );

      if (!rpcErr && Array.isArray(rpcData)) {
        setCommunities(rpcData as DiscoverRow[]);
      } else {
        // Fallback to direct RLS-filtered table query if RPC signature isn't present yet
        let q = supabase
          .from("communities")
          .select(
            "id, slug, name, description, cover_url, primary_language, visibility",
          )
          .eq("is_archived", false)
          .in("visibility", ["public", "request_to_join"])
          .order("created_at", { ascending: false })
          .limit(24);

        if (language) q = q.eq("primary_language", language);
        if (query.trim()) q = q.ilike("name", `%${query.trim()}%`);

        const { data: directData, error: directErr } = await q;
        if (directErr) throw directErr;
        setCommunities((directData as DiscoverRow[]) || []);
      }
    } catch (err) {
      setError(
        err instanceof Error ? err.message : "Could not load communities right now.",
      );
    } finally {
      setLoading(false);
    }
  }, [query, language, topicId]);

  useEffect(() => {
    if (configured) loadCommunities();
  }, [configured, loadCommunities]);

  async function handleJoin(community: DiscoverRow) {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    const {
      data: { user },
    } = await supabase.auth.getUser();
    if (!user) {
      router.push(`/auth?next=/discover`);
      return;
    }

    setJoiningId(community.id);
    setFeedback(null);
    setError(null);
    try {
      const { data, error: rpcErr } = await supabase.rpc("join_community", {
        p_community_id: community.id,
      });
      if (rpcErr) {
        setError(rpcErr.message);
        return;
      }
      const rpcStatus =
        data && typeof data === "object" && "status" in data
          ? String((data as { status?: unknown }).status ?? "")
          : typeof data === "string"
            ? data
            : "";
      const status =
        rpcStatus ||
        (community.visibility === "request_to_join" ? "pending" : "active");
      setMembershipMap((prev) => ({ ...prev, [community.id]: status }));
      setFeedback(
        status === "pending"
          ? `Join request sent to ${community.name}.`
          : `You joined ${community.name}.`,
      );
    } catch {
      setError("Could not process join request right now.");
    } finally {
      setJoiningId(null);
    }
  }

  if (!configured) {
    return (
      <div className="container page-section">
        <div className={styles.headerRow}>
          <div>
            <h1 className="text-page-title">Discover communities</h1>
            <p className="text-body text-secondary" style={{ margin: "6px 0 0" }}>
              Browse moderated interest circles by topic, language, and live activity.
            </p>
          </div>
        </div>
        <SetupRequiredState
          service="Supabase"
          description="Community discovery queries live PostgreSQL records filtered by language, curated topics, bans, and visibility rules. Add your Supabase keys to web/.env.local to browse real communities."
        />
      </div>
    );
  }

  return (
    <div className="container page-section">
      <div className={styles.headerRow}>
        <div>
          <h1 className="text-page-title">Discover communities</h1>
          <p className="text-body text-secondary" style={{ margin: "6px 0 0" }}>
            Curated, moderated spaces filtered by your languages and interests.
          </p>
        </div>
        <Link href="/communities?create=1" className="btn btn-primary">
          <Plus size={17} />
          Create community
        </Link>
      </div>

      {feedback ? (
        <div className="banner banner-live" role="status" style={{ marginBottom: "16px" }}>
          {feedback}
        </div>
      ) : null}

      <form
        className={styles.filterBar}
        onSubmit={(e) => {
          e.preventDefault();
          loadCommunities();
        }}
      >
        <div className={styles.searchWrap}>
          <Search size={16} className={styles.searchIcon} aria-hidden="true" />
          <input
            type="search"
            className={`input ${styles.searchInput}`}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search by community name or keyword…"
            aria-label="Search communities"
          />
        </div>

        <select
          className="select"
          value={topicId}
          onChange={(e) => setTopicId(e.target.value)}
          aria-label="Filter by topic"
        >
          <option value="">All topics</option>
          {topics.map((t) => (
            <option key={t.id} value={t.id}>
              {t.name}
            </option>
          ))}
        </select>

        <select
          className="select"
          value={language}
          onChange={(e) => setLanguage(e.target.value)}
          aria-label="Filter by language"
        >
          <option value="">All languages</option>
          {SUPPORTED_LANGUAGES.map((l) => (
            <option key={l.code} value={l.code}>
              {l.label} ({l.code})
            </option>
          ))}
        </select>

        <button type="submit" className="btn btn-secondary">
          Filter
        </button>
      </form>

      {loading ? (
        <CardGridSkeleton count={6} />
      ) : error ? (
        <ErrorState description={error} onRetry={loadCommunities} />
      ) : communities.length === 0 ? (
        <EmptyState
          icon={<Users size={22} />}
          title="No matching communities found"
          description="Try broadening your filters or start the first community for this topic."
          action={
            <>
              {(query || language || topicId) ? (
                <button
                  type="button"
                  className="btn btn-secondary"
                  onClick={() => {
                    setQuery("");
                    setLanguage("");
                    setTopicId("");
                  }}
                >
                  Clear filters
                </button>
              ) : null}
              <Link href="/communities?create=1" className="btn btn-primary">
                Create a community
              </Link>
            </>
          }
        />
      ) : (
        <div className={styles.grid}>
          {communities.map((c, idx) => {
            const cover = c.cover_url || COVER_IMAGES[idx % COVER_IMAGES.length];
            const memStatus = membershipMap[c.id];
            const isMember = memStatus === "active";
            const isPending = memStatus === "pending";

            return (
              <article key={c.id} className={styles.card}>
                <Link href={`/communities/${c.slug}`} className={styles.cover}>
                  <img src={cover} alt={c.name} />
                  <div className={styles.coverBadges}>
                    <span className="badge badge-neutral">
                      {c.visibility === "public"
                        ? "Public"
                        : c.visibility === "request_to_join"
                          ? "Request to join"
                          : "Invite only"}
                    </span>
                    {c.live_room_count && c.live_room_count > 0 ? (
                      <span className="badge badge-live">
                        <span className="live-dot" aria-hidden="true" />
                        {c.live_room_count} live
                      </span>
                    ) : null}
                  </div>
                </Link>

                <div className={styles.body}>
                  <Link href={`/communities/${c.slug}`}>
                    <h2 className="text-card-title">{c.name}</h2>
                  </Link>
                  <p className={styles.desc}>{c.description}</p>

                  <div className={styles.metaRow}>
                    <span className="badge badge-neutral">
                      {LANGUAGE_MAP[c.primary_language] || c.primary_language.toUpperCase()}
                    </span>
                    {typeof c.member_count === "number" ? (
                      <span className="text-caption text-tertiary">
                        <Users size={13} style={{ verticalAlign: "-2px", marginRight: 4 }} />
                        {c.member_count} {c.member_count === 1 ? "member" : "members"}
                      </span>
                    ) : null}
                  </div>

                  <div className={styles.footer}>
                    <Link
                      href={`/communities/${c.slug}`}
                      className="btn btn-ghost btn-sm"
                    >
                      View hub
                    </Link>

                    {isMember ? (
                      <Link
                        href={`/communities/${c.slug}`}
                        className="btn btn-secondary btn-sm"
                      >
                        Open
                      </Link>
                    ) : isPending ? (
                      <span className="badge badge-warn">Request pending</span>
                    ) : (
                      <button
                        type="button"
                        className="btn btn-primary btn-sm"
                        disabled={joiningId === c.id}
                        onClick={() => handleJoin(c)}
                      >
                        {joiningId === c.id
                          ? "Sending…"
                          : c.visibility === "request_to_join"
                            ? "Request to join"
                            : "Join"}
                      </button>
                    )}
                  </div>
                </div>
              </article>
            );
          })}
        </div>
      )}
    </div>
  );
}
