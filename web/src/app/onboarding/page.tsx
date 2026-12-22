"use client";

import { ArrowLeft, ArrowRight, Check } from "lucide-react";
import { useRouter } from "next/navigation";
import { useEffect, useMemo, useState } from "react";
import { ListSkeleton } from "@/components/Skeleton";
import { ErrorState, SetupRequiredState } from "@/components/StateViews";
import {
  CANONICAL_PLATFORM_GUIDELINES,
  CURRENT_GUIDELINES_VERSION,
  SUPPORTED_LANGUAGES,
} from "@/lib/constants";
import { isSupabaseClientConfigured } from "@/lib/env";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type { GuidelinesDocument, Topic } from "@/lib/types";
import styles from "./onboarding.module.css";

export default function OnboardingPage() {
  const router = useRouter();
  const configured = isSupabaseClientConfigured();

  const [step, setStep] = useState<1 | 2 | 3>(1);
  const [loading, setLoading] = useState(configured);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  const [selectedLanguages, setSelectedLanguages] = useState<string[]>(["en"]);
  const [topics, setTopics] = useState<Topic[]>([]);
  const [selectedTopicIds, setSelectedTopicIds] = useState<string[]>([]);
  const [guidelines, setGuidelines] = useState<GuidelinesDocument | null>(null);
  const [accepted, setAccepted] = useState(false);

  async function loadData() {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setLoading(true);
    setError(null);
    try {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!user) {
        router.push("/auth?next=/onboarding");
        return;
      }

      const [topicsRes, guidelinesRes, profileRes, interestsRes] = await Promise.all([
        supabase
          .from("topics")
          .select("id, slug, name, category, description, icon, is_active")
          .eq("is_active", true)
          .order("category")
          .order("name"),
        supabase
          .from("guidelines_documents")
          .select("id, version, title, body_markdown, published_at, is_current")
          .eq("is_current", true)
          .maybeSingle(),
        supabase
          .from("profiles")
          .select("languages")
          .eq("user_id", user.id)
          .maybeSingle(),
        supabase
          .from("user_interests")
          .select("topic_id")
          .eq("user_id", user.id),
      ]);

      if (topicsRes.error) throw topicsRes.error;
      setTopics((topicsRes.data as Topic[]) || []);
      if (guidelinesRes.data) setGuidelines(guidelinesRes.data as GuidelinesDocument);
      if (profileRes.data?.languages && Array.isArray(profileRes.data.languages) && profileRes.data.languages.length > 0) {
        setSelectedLanguages(profileRes.data.languages);
      }
      if (interestsRes.data && interestsRes.data.length > 0) {
        setSelectedTopicIds(interestsRes.data.map((r) => r.topic_id as string));
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load onboarding data.");
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    if (configured) loadData();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [configured]);

  const groupedTopics = useMemo(() => {
    const map = new Map<string, Topic[]>();
    for (const t of topics) {
      const cat = t.category || "General";
      const list = map.get(cat) ?? [];
      list.push(t);
      map.set(cat, list);
    }
    return Array.from(map.entries());
  }, [topics]);

  if (!configured) {
    return (
      <div className="container-form page-section">
        <SetupRequiredState
          service="Supabase"
          description="Onboarding saves your spoken languages, curated interests, and guidelines acknowledgement directly to PostgreSQL."
        />
      </div>
    );
  }

  function toggleLang(code: string) {
    setSelectedLanguages((prev) =>
      prev.includes(code)
        ? prev.length > 1
          ? prev.filter((c) => c !== code)
          : prev
        : [...prev, code],
    );
  }

  function toggleTopic(id: string) {
    setSelectedTopicIds((prev) =>
      prev.includes(id) ? prev.filter((t) => t !== id) : [...prev, id],
    );
  }

  async function finishOnboarding() {
    if (!accepted) {
      setError("Please read and accept the Community Guidelines to continue.");
      return;
    }
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    setSaving(true);
    setError(null);
    try {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!user) {
        router.push("/auth?next=/onboarding");
        return;
      }

      // 1. Update languages & onboarding status
      const { error: profErr } = await supabase
        .from("profiles")
        .update({
          languages: selectedLanguages,
          onboarding_completed: true,
        })
        .eq("user_id", user.id);
      if (profErr) throw profErr;

      // 2. Replace user_interests
      await supabase.from("user_interests").delete().eq("user_id", user.id);
      if (selectedTopicIds.length > 0) {
        const { error: intErr } = await supabase.from("user_interests").insert(
          selectedTopicIds.map((topic_id) => ({ user_id: user.id, topic_id })),
        );
        if (intErr) throw intErr;
      }

      // 3. Call accept_guidelines RPC
      const version = guidelines?.version || CURRENT_GUIDELINES_VERSION;
      const { error: rpcErr } = await supabase.rpc("accept_guidelines", {
        p_version: version,
      });
      if (rpcErr) throw rpcErr;

      router.push("/discover");
      router.refresh();
    } catch (err) {
      setError(
        err instanceof Error ? err.message : "Could not save onboarding preferences.",
      );
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="container-form page-section">
      <div style={{ marginBottom: "20px" }}>
        <h1 className="text-page-title">Set up your Hearth profile</h1>
        <p className="text-body text-secondary" style={{ margin: "6px 0 0" }}>
          Step {step} of 3 — Personalize your discovery experience and acknowledge community safety standards.
        </p>
      </div>

      {loading ? (
        <ListSkeleton rows={4} />
      ) : error && topics.length === 0 ? (
        <ErrorState description={error} onRetry={loadData} />
      ) : (
        <div className={styles.card}>
          <div className={styles.stepBar} aria-hidden="true">
            <div className={`${styles.stepDot} ${step >= 1 ? styles.stepDotActive : ""}`} />
            <div className={`${styles.stepDot} ${step >= 2 ? styles.stepDotActive : ""}`} />
            <div className={`${styles.stepDot} ${step >= 3 ? styles.stepDotActive : ""}`} />
          </div>

          {error ? (
            <div className="banner banner-danger" role="alert">
              {error}
            </div>
          ) : null}

          {step === 1 ? (
            <div style={{ display: "flex", flexDirection: "column", gap: "16px" }}>
              <div>
                <h2 className="text-section-title">Languages you speak</h2>
                <p className="text-caption text-secondary" style={{ margin: "4px 0 0" }}>
                  Select one or more ISO 639-1 languages so we can surface relevant communities.
                </p>
              </div>
              <div className={styles.chipGrid}>
                {SUPPORTED_LANGUAGES.map((lang) => {
                  const active = selectedLanguages.includes(lang.code);
                  return (
                    <button
                      key={lang.code}
                      type="button"
                      className={`chip ${active ? "chip-active" : ""}`}
                      onClick={() => toggleLang(lang.code)}
                      aria-pressed={active}
                    >
                      {active ? <Check size={14} /> : null}
                      <span>{lang.label}</span>
                      <span style={{ opacity: 0.7, fontWeight: 400 }}>{lang.native}</span>
                    </button>
                  );
                })}
              </div>
            </div>
          ) : null}

          {step === 2 ? (
            <div style={{ display: "flex", flexDirection: "column", gap: "18px" }}>
              <div>
                <h2 className="text-section-title">Pick your interests</h2>
                <p className="text-caption text-secondary" style={{ margin: "4px 0 0" }}>
                  Select at least 3 topics to tailor discovery ({selectedTopicIds.length} selected).
                </p>
              </div>
              {groupedTopics.length === 0 ? (
                <p className="text-secondary text-caption">
                  No curated topics are seeded yet. You can proceed and update your interests later in Settings.
                </p>
              ) : (
                groupedTopics.map(([category, items]) => (
                  <div key={category} className={styles.topicGroup}>
                    <span className={styles.groupLabel}>{category}</span>
                    <div className={styles.chipGrid}>
                      {items.map((topic) => {
                        const active = selectedTopicIds.includes(topic.id);
                        return (
                          <button
                            key={topic.id}
                            type="button"
                            className={`chip ${active ? "chip-active" : ""}`}
                            onClick={() => toggleTopic(topic.id)}
                            aria-pressed={active}
                          >
                            {active ? <Check size={14} /> : null}
                            {topic.name}
                          </button>
                        );
                      })}
                    </div>
                  </div>
                ))
              )}
            </div>
          ) : null}

          {step === 3 ? (
            <div style={{ display: "flex", flexDirection: "column", gap: "16px" }}>
              <div>
                <h2 className="text-section-title">
                  Community Guidelines (v{guidelines?.version || CURRENT_GUIDELINES_VERSION})
                </h2>
                <p className="text-caption text-secondary" style={{ margin: "4px 0 0" }}>
                  Everyone on Hearth commits to these standards before entering any community or video room.
                </p>
              </div>

              <div className={styles.guidelinesBox}>
                {guidelines?.body_markdown ? (
                  <div style={{ whiteSpace: "pre-wrap", lineHeight: 1.6 }}>
                    {guidelines.body_markdown}
                  </div>
                ) : (
                  CANONICAL_PLATFORM_GUIDELINES.sections.map((s) => (
                    <div key={s.heading}>
                      <strong style={{ display: "block", marginBottom: "2px" }}>
                        {s.heading}
                      </strong>
                      <span className="text-secondary">{s.body}</span>
                    </div>
                  ))
                )}
              </div>

              <label className={styles.checkboxRow}>
                <input
                  type="checkbox"
                  checked={accepted}
                  onChange={(e) => setAccepted(e.target.checked)}
                />
                <span>
                  I have read and agree to uphold the Hearth Community Guidelines. I understand that violations may lead to removal or suspension.
                </span>
              </label>
            </div>
          ) : null}

          <div className={styles.footer}>
            {step > 1 ? (
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => setStep((s) => (s === 3 ? 2 : 1))}
                disabled={saving}
              >
                <ArrowLeft size={16} />
                Back
              </button>
            ) : (
              <span />
            )}

            {step < 3 ? (
              <button
                type="button"
                className="btn btn-primary"
                onClick={() => {
                  setError(null);
                  if (step === 1 && selectedLanguages.length === 0) {
                    setError("Select at least one language.");
                    return;
                  }
                  if (step === 2 && topics.length >= 3 && selectedTopicIds.length < 3) {
                    setError("Please choose at least 3 interests to continue.");
                    return;
                  }
                  setStep((s) => (s === 1 ? 2 : 3));
                }}
              >
                Continue
                <ArrowRight size={16} />
              </button>
            ) : (
              <button
                type="button"
                className="btn btn-primary"
                onClick={finishOnboarding}
                disabled={!accepted || saving}
              >
                {saving ? "Saving…" : "Accept & enter Hearth"}
                <Check size={16} />
              </button>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
