"use client";

import { ArrowRight, Plus, Users, X } from "lucide-react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useState } from "react";
import { ListSkeleton } from "@/components/Skeleton";
import { EmptyState, ErrorState, SetupRequiredState } from "@/components/StateViews";
import { LANGUAGE_MAP, ROLE_LABELS, SUPPORTED_LANGUAGES } from "@/lib/constants";
import { isSupabaseClientConfigured } from "@/lib/env";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type { Community, CommunityVisibility, MembershipRole, MembershipStatus, Topic } from "@/lib/types";
import { createCommunitySchema, slugifyCommunityName } from "@/lib/validation";
import styles from "./communities.module.css";

interface MembershipRow {
  role: MembershipRole;
  status: MembershipStatus;
  communities: Pick<
    Community,
    "id" | "slug" | "name" | "description" | "primary_language" | "visibility" | "is_archived"
  > | null;
}

function CommunitiesContent() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const configured = isSupabaseClientConfigured();

  const [showCreate, setShowCreate] = useState(searchParams.get("create") === "1");
  const [loading, setLoading] = useState(configured);
  const [error, setError] = useState<string | null>(null);
  const [memberships, setMemberships] = useState<MembershipRow[]>([]);
  const [topics, setTopics] = useState<Topic[]>([]);

  // Create form state
  const [name, setName] = useState("");
  const [slug, setSlug] = useState("");
  const [slugTouched, setSlugTouched] = useState(false);
  const [description, setDescription] = useState("");
  const [primaryLanguage, setPrimaryLanguage] = useState("en");
  const [visibility, setVisibility] = useState<CommunityVisibility>("public");
  const [guidelinesText, setGuidelinesText] = useState("");
  const [maxRoomSize, setMaxRoomSize] = useState(12);
  const [selectedTopicIds, setSelectedTopicIds] = useState<string[]>([]);
  const [submitting, setSubmitting] = useState(false);
  const [formError, setFormError] = useState<string | null>(null);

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
        router.push("/auth?next=/communities");
        return;
      }

      const [memRes, topicsRes] = await Promise.all([
        supabase
          .from("community_memberships")
          .select(
            "role, status, communities(id, slug, name, description, primary_language, visibility, is_archived)",
          )
          .eq("user_id", user.id)
          .in("status", ["active", "pending"]),
        supabase
          .from("topics")
          .select("id, slug, name, category, description, icon, is_active")
          .eq("is_active", true)
          .order("name"),
      ]);

      if (memRes.error) throw memRes.error;
      setMemberships((memRes.data as unknown as MembershipRow[]) || []);
      if (!topicsRes.error && topicsRes.data) {
        setTopics(topicsRes.data as Topic[]);
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load your communities.");
    } finally {
      setLoading(false);
    }
  }, [router]);

  useEffect(() => {
    if (configured) loadData();
  }, [configured, loadData]);

  async function handleCreate(e: React.FormEvent) {
    e.preventDefault();
    setFormError(null);

    const parsed = createCommunitySchema.safeParse({
      name,
      slug,
      description,
      primary_language: primaryLanguage,
      visibility,
      guidelines_text: guidelinesText.trim() || undefined,
      max_room_size: Number(maxRoomSize),
      topic_ids: selectedTopicIds,
    });

    if (!parsed.success) {
      setFormError(parsed.error.issues[0]?.message || "Please check all fields.");
      return;
    }

    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    setSubmitting(true);
    try {
      const { error: rpcErr } = await supabase.rpc(
        "create_community_with_topics",
        {
          p_name: parsed.data.name,
          p_slug: parsed.data.slug,
          p_description: parsed.data.description,
          p_primary_language: parsed.data.primary_language,
          p_visibility: parsed.data.visibility,
          p_guidelines_text: parsed.data.guidelines_text ?? null,
          p_max_room_size: parsed.data.max_room_size,
          p_topic_ids: parsed.data.topic_ids,
        },
      );

      if (rpcErr) {
        setFormError(rpcErr.message);
        return;
      }

      setShowCreate(false);
      router.push(`/communities/${parsed.data.slug}`);
    } catch {
      setFormError("Could not create community right now.");
    } finally {
      setSubmitting(false);
    }
  }

  if (!configured) {
    return (
      <div className="container page-section">
        <SetupRequiredState
          service="Supabase"
          description="Your joined communities, pending requests, and community creation use live Supabase tables and RPCs."
        />
      </div>
    );
  }

  const active = memberships.filter((m) => m.status === "active" && m.communities);
  const pending = memberships.filter((m) => m.status === "pending" && m.communities);

  return (
    <div className="container page-section">
      <div className={styles.headerRow}>
        <div>
          <h1 className="text-page-title">Your communities</h1>
          <p className="text-body text-secondary" style={{ margin: "6px 0 0" }}>
            Manage the spaces you participate in, moderate, or have requested to join.
          </p>
        </div>
        <button
          type="button"
          className={showCreate ? "btn btn-secondary" : "btn btn-primary"}
          onClick={() => setShowCreate((v) => !v)}
        >
          {showCreate ? <X size={16} /> : <Plus size={17} />}
          {showCreate ? "Close form" : "Create community"}
        </button>
      </div>

      {showCreate ? (
        <form onSubmit={handleCreate} className={styles.createCard} noValidate>
          <h2 className="text-section-title">Start a new community</h2>

          {formError ? (
            <div className="banner banner-danger" role="alert">
              {formError}
            </div>
          ) : null}

          <div className={styles.formGrid}>
            <div className="field">
              <label htmlFor="c-name" className="label">
                Community name
              </label>
              <input
                id="c-name"
                className="input"
                value={name}
                onChange={(e) => {
                  const val = e.target.value;
                  setName(val);
                  if (!slugTouched) setSlug(slugifyCommunityName(val));
                }}
                placeholder="Sunday Essays & Tea"
                required
              />
            </div>

            <div className="field">
              <label htmlFor="c-slug" className="label">
                URL handle
              </label>
              <input
                id="c-slug"
                className="input mono"
                value={slug}
                onChange={(e) => {
                  setSlugTouched(true);
                  setSlug(e.target.value.toLowerCase());
                }}
                placeholder="sunday-essays-and-tea"
                required
              />
            </div>
          </div>

          <div className="field">
            <label htmlFor="c-desc" className="label">
              Description
            </label>
            <textarea
              id="c-desc"
              className="textarea"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              placeholder="Explain what this community talks about, how often you meet, and who feels at home here."
              required
            />
          </div>

          <div className={styles.formGrid}>
            <div className="field">
              <label htmlFor="c-lang" className="label">
                Primary language
              </label>
              <select
                id="c-lang"
                className="select"
                value={primaryLanguage}
                onChange={(e) => setPrimaryLanguage(e.target.value)}
              >
                {SUPPORTED_LANGUAGES.map((l) => (
                  <option key={l.code} value={l.code}>
                    {l.label} ({l.native})
                  </option>
                ))}
              </select>
            </div>

            <div className="field">
              <label htmlFor="c-vis" className="label">
                Visibility
              </label>
              <select
                id="c-vis"
                className="select"
                value={visibility}
                onChange={(e) => setVisibility(e.target.value as CommunityVisibility)}
              >
                <option value="public">Public — anyone can discover &amp; join</option>
                <option value="request_to_join">
                  Request to join — moderators approve members
                </option>
                <option value="invite_only">Invite only — unlisted</option>
              </select>
            </div>
          </div>

          <div className={styles.formGrid}>
            <div className="field">
              <label htmlFor="c-size" className="label">
                Max video room size
              </label>
              <input
                id="c-size"
                type="number"
                min={2}
                max={50}
                className="input"
                value={maxRoomSize}
                onChange={(e) => setMaxRoomSize(Number(e.target.value))}
              />
            </div>
          </div>

          <div className="field">
            <span className="label">Topics (select 1–5)</span>
            {topics.length === 0 ? (
              <span className="field-hint">
                No curated topics available yet in database.
              </span>
            ) : (
              <div className={styles.chipRow}>
                {topics.map((t) => {
                  const activeChip = selectedTopicIds.includes(t.id);
                  return (
                    <button
                      key={t.id}
                      type="button"
                      className={`chip ${activeChip ? "chip-active" : ""}`}
                      onClick={() => {
                        setSelectedTopicIds((prev) =>
                          prev.includes(t.id)
                            ? prev.filter((id) => id !== t.id)
                            : prev.length < 5
                              ? [...prev, t.id]
                              : prev,
                        );
                      }}
                    >
                      {t.name}
                    </button>
                  );
                })}
              </div>
            )}
          </div>

          <div className="field">
            <label htmlFor="c-guidelines" className="label">
              Community-specific guidelines (optional)
            </label>
            <textarea
              id="c-guidelines"
              className="textarea"
              value={guidelinesText}
              onChange={(e) => setGuidelinesText(e.target.value)}
              placeholder="Any additional norms beyond Hearth's platform guidelines."
            />
          </div>

          <div style={{ display: "flex", justifyContent: "flex-end", gap: "10px" }}>
            <button
              type="button"
              className="btn btn-secondary"
              onClick={() => setShowCreate(false)}
              disabled={submitting}
            >
              Cancel
            </button>
            <button type="submit" className="btn btn-primary" disabled={submitting}>
              {submitting ? "Creating…" : "Create community"}
            </button>
          </div>
        </form>
      ) : null}

      {loading ? (
        <ListSkeleton rows={4} />
      ) : error ? (
        <ErrorState description={error} onRetry={loadData} />
      ) : active.length === 0 && pending.length === 0 ? (
        <EmptyState
          icon={<Users size={22} />}
          title="You haven’t joined any communities yet"
          description="Discover curated interest groups or start a new community around something you care about."
          action={
            <>
              <Link href="/discover" className="btn btn-primary">
                Explore communities
              </Link>
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => setShowCreate(true)}
              >
                Create one
              </button>
            </>
          }
        />
      ) : (
        <>
          {active.length > 0 ? (
            <section className={styles.section}>
              <h2 className={styles.sectionTitle}>Active memberships ({active.length})</h2>
              <div className={styles.grid}>
                {active.map((m) => {
                  const c = m.communities!;
                  return (
                    <article key={c.id} className={styles.card}>
                      <div className={styles.metaRow}>
                        <span className="badge badge-accent">
                          {ROLE_LABELS[m.role] || m.role}
                        </span>
                        <span className="badge badge-neutral">
                          {LANGUAGE_MAP[c.primary_language] || c.primary_language}
                        </span>
                        {c.is_archived ? (
                          <span className="badge badge-warn">Archived</span>
                        ) : null}
                      </div>
                      <h3 className="text-card-title">{c.name}</h3>
                      <p className="text-body text-secondary" style={{ margin: 0, fontSize: "0.875rem" }}>
                        {c.description}
                      </p>
                      <div style={{ marginTop: "auto", paddingTop: "8px" }}>
                        <Link
                          href={`/communities/${c.slug}`}
                          className="btn btn-secondary btn-sm"
                        >
                          Open community
                          <ArrowRight size={14} />
                        </Link>
                      </div>
                    </article>
                  );
                })}
              </div>
            </section>
          ) : null}

          {pending.length > 0 ? (
            <section className={styles.section}>
              <h2 className={styles.sectionTitle}>Pending requests ({pending.length})</h2>
              <div className={styles.grid}>
                {pending.map((m) => {
                  const c = m.communities!;
                  return (
                    <article key={c.id} className={styles.card}>
                      <div className={styles.metaRow}>
                        <span className="badge badge-warn">Awaiting approval</span>
                      </div>
                      <h3 className="text-card-title">{c.name}</h3>
                      <p className="text-body text-secondary" style={{ margin: 0, fontSize: "0.875rem" }}>
                        {c.description}
                      </p>
                    </article>
                  );
                })}
              </div>
            </section>
          ) : null}
        </>
      )}
    </div>
  );
}

export default function CommunitiesPage() {
  return (
    <Suspense fallback={<div className="container page-section"><ListSkeleton rows={4} /></div>}>
      <CommunitiesContent />
    </Suspense>
  );
}
