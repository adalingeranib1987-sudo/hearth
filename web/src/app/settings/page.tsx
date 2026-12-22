"use client";

import {
  Ban,
  Download,
  Lock,
  ShieldAlert,
  Trash2,
  User,
} from "lucide-react";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useState } from "react";
import { ConfirmModal } from "@/components/ConfirmModal";
import { ListSkeleton } from "@/components/Skeleton";
import { EmptyState, ErrorState, SetupRequiredState } from "@/components/StateViews";
import { SUPPORTED_LANGUAGES } from "@/lib/constants";
import { isSupabaseClientConfigured } from "@/lib/env";
import { extractErrorMessage } from "@/lib/errors";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type {
  Discoverability,
  InvitationPolicy,
  ThemePreference,
  Topic,
  UserBlock,
  UserPrivacySettings,
} from "@/lib/types";
import { privacySettingsSchema, profileUpdateSchema } from "@/lib/validation";
import styles from "./settings.module.css";

type SettingsTab = "profile" | "privacy" | "safety" | "account";

function SettingsContent() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const configured = isSupabaseClientConfigured();

  const initialTab = searchParams.get("tab") as SettingsTab | null;
  const [tab, setTab] = useState<SettingsTab>(
    initialTab && ["profile", "privacy", "safety", "account"].includes(initialTab)
      ? initialTab
      : "profile",
  );

  const [loading, setLoading] = useState(configured);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [userId, setUserId] = useState<string | null>(null);

  // Profile state
  const [displayName, setDisplayName] = useState("");
  const [username, setUsername] = useState("");
  const [bio, setBio] = useState("");
  const [languages, setLanguages] = useState<string[]>(["en"]);
  const [timezone, setTimezone] = useState("UTC");
  const [themePref, setThemePref] = useState<ThemePreference>("system");
  const [allTopics, setAllTopics] = useState<Topic[]>([]);
  const [interestIds, setInterestIds] = useState<string[]>([]);

  // Privacy state
  const [privacy, setPrivacy] = useState<Omit<UserPrivacySettings, "user_id" | "updated_at">>({
    discoverability: "community_members_only",
    invitation_policy: "anyone_in_shared_community",
    show_online_status: true,
    default_mic_on: false,
    default_camera_on: false,
    notify_room_live: true,
    notify_invites: true,
    notify_join_approved: true,
    notify_new_messages: true,
    notify_moderation: true,
  });

  // Safety & Blocks
  const [blocks, setBlocks] = useState<UserBlock[]>([]);

  // Account
  const [newPassword, setNewPassword] = useState("");
  const [deleteOpen, setDeleteOpen] = useState(false);
  const [deletePhrase, setDeletePhrase] = useState("");
  const [deleting, setDeleting] = useState(false);

  const loadSettings = useCallback(async () => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setLoading(true);
    setError(null);
    try {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!user) {
        router.push("/auth?next=/settings");
        return;
      }
      setUserId(user.id);

      const [profRes, privRes, topicsRes, intRes, blkRes] = await Promise.all([
        supabase.from("profiles").select("*").eq("user_id", user.id).maybeSingle(),
        supabase
          .from("user_privacy_settings")
          .select("*")
          .eq("user_id", user.id)
          .maybeSingle(),
        supabase
          .from("topics")
          .select("id, slug, name, category, description, icon, is_active")
          .eq("is_active", true)
          .order("name"),
        supabase.from("user_interests").select("topic_id").eq("user_id", user.id),
        supabase
          .from("blocks")
          .select("blocker_id, blocked_id, reason, created_at")
          .eq("blocker_id", user.id),
      ]);

      if (profRes.data) {
        setDisplayName(profRes.data.display_name || "");
        setUsername(profRes.data.username || "");
        setBio(profRes.data.bio || "");
        setLanguages(
          Array.isArray(profRes.data.languages) && profRes.data.languages.length > 0
            ? profRes.data.languages
            : ["en"],
        );
        setTimezone(profRes.data.timezone || "UTC");
        setThemePref((profRes.data.theme_preference as ThemePreference) || "system");
      }

      if (privRes.data) {
        setPrivacy({
          discoverability: privRes.data.discoverability as Discoverability,
          invitation_policy: privRes.data.invitation_policy as InvitationPolicy,
          show_online_status: Boolean(privRes.data.show_online_status),
          default_mic_on: Boolean(privRes.data.default_mic_on),
          default_camera_on: Boolean(privRes.data.default_camera_on),
          notify_room_live: Boolean(privRes.data.notify_room_live),
          notify_invites: Boolean(privRes.data.notify_invites),
          notify_join_approved: Boolean(privRes.data.notify_join_approved ?? true),
          notify_new_messages: Boolean(privRes.data.notify_new_messages),
          notify_moderation: Boolean(privRes.data.notify_moderation),
        });
      }

      if (topicsRes.data) setAllTopics(topicsRes.data as Topic[]);
      if (intRes.data) setInterestIds(intRes.data.map((r) => r.topic_id as string));
      if (blkRes.data) setBlocks(blkRes.data as unknown as UserBlock[]);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load settings.");
    } finally {
      setLoading(false);
    }
  }, [router]);

  useEffect(() => {
    if (configured) loadSettings();
  }, [configured, loadSettings]);

  async function saveProfile(e: React.FormEvent) {
    e.preventDefault();
    if (!userId) return;
    setError(null);
    setNotice(null);

    const parsed = profileUpdateSchema.safeParse({
      display_name: displayName,
      username,
      bio: bio.trim(),
      languages,
      timezone,
      theme_preference: themePref,
    });
    if (!parsed.success) {
      setError(parsed.error.issues[0]?.message || "Please check your profile fields.");
      return;
    }

    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setSaving(true);
    try {
      const { error: upErr } = await supabase
        .from("profiles")
        .update(parsed.data)
        .eq("user_id", userId);
      if (upErr) throw upErr;

      // Sync interests
      await supabase.from("user_interests").delete().eq("user_id", userId);
      if (interestIds.length > 0) {
        await supabase.from("user_interests").insert(
          interestIds.map((topic_id) => ({ user_id: userId, topic_id })),
        );
      }

      // Apply theme immediately
      if (themePref === "light" || themePref === "dark") {
        document.documentElement.setAttribute("data-theme", themePref);
        localStorage.setItem("hearth-theme", themePref);
      } else {
        document.documentElement.removeAttribute("data-theme");
        localStorage.removeItem("hearth-theme");
      }

      setNotice("Profile preferences saved.");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not save profile.");
    } finally {
      setSaving(false);
    }
  }

  async function savePrivacy(e: React.FormEvent) {
    e.preventDefault();
    if (!userId) return;
    setError(null);
    setNotice(null);

    const parsed = privacySettingsSchema.safeParse(privacy);
    if (!parsed.success) {
      setError("Invalid privacy setting value.");
      return;
    }

    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setSaving(true);
    try {
      const { error: upErr } = await supabase.from("user_privacy_settings").upsert(
        { user_id: userId, ...parsed.data },
        { onConflict: "user_id" },
      );
      if (upErr) throw upErr;
      setNotice("Privacy & notification settings saved.");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not save privacy settings.");
    } finally {
      setSaving(false);
    }
  }

  async function unblockUser(blockedId: string) {
    if (!userId) return;
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    const { error: delErr } = await supabase
      .from("blocks")
      .delete()
      .eq("blocker_id", userId)
      .eq("blocked_id", blockedId);
    if (delErr) {
      setError(delErr.message);
      return;
    }
    setBlocks((prev) => prev.filter((b) => b.blocked_id !== blockedId));
    setNotice("User unblocked.");
  }

  async function handleChangePassword(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setNotice(null);
    if (newPassword.length < 8) {
      setError("New password must be at least 8 characters.");
      return;
    }
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setSaving(true);
    try {
      const { error: pwErr } = await supabase.auth.updateUser({
        password: newPassword,
      });
      if (pwErr) throw pwErr;
      setNewPassword("");
      setNotice("Password updated successfully.");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not update password.");
    } finally {
      setSaving(false);
    }
  }

  async function handleExportData() {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setError(null);
    setSaving(true);
    try {
      const { data, error: rpcErr } = await supabase.rpc("export_my_data");
      if (rpcErr) throw rpcErr;
      const blob = new Blob([JSON.stringify(data, null, 2)], {
        type: "application/json",
      });
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = `hearth-data-export-${new Date().toISOString().slice(0, 10)}.json`;
      a.click();
      URL.revokeObjectURL(url);
      setNotice("Your data export download has started.");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not export data.");
    } finally {
      setSaving(false);
    }
  }

  async function handleDeleteAccount() {
    if (deletePhrase !== "DELETE MY ACCOUNT") {
      setError('Type "DELETE MY ACCOUNT" exactly to confirm deletion.');
      return;
    }
    setDeleting(true);
    setError(null);
    try {
      const res = await fetch("/api/account/delete", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ confirmation: deletePhrase }),
      });
      const json = await res.json();
      if (!res.ok) {
        setError(extractErrorMessage(json, "Could not delete account."));
        return;
      }

      const supabase = createSupabaseBrowserClient();
      if (supabase) await supabase.auth.signOut();
      setDeleteOpen(false);
      router.push("/");
      router.refresh();
    } catch {
      setError("Network error while deleting account. Please retry.");
    } finally {
      setDeleting(false);
    }
  }

  if (!configured) {
    return (
      <div className="container-form page-section">
        <SetupRequiredState
          service="Supabase"
          description="Profile, privacy preferences, block lists, data export, and account deletion require a connected Supabase backend."
        />
      </div>
    );
  }

  return (
    <div className="container-form page-section">
      <div style={{ marginBottom: "20px" }}>
        <h1 className="text-page-title">Settings</h1>
        <p className="text-body text-secondary" style={{ margin: "6px 0 0" }}>
          Manage your profile, privacy controls, blocked members, and account data.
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
          aria-selected={tab === "profile"}
          className={`tab ${tab === "profile" ? "tab-active" : ""}`}
          onClick={() => setTab("profile")}
        >
          <User size={15} /> Profile
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "privacy"}
          className={`tab ${tab === "privacy" ? "tab-active" : ""}`}
          onClick={() => setTab("privacy")}
        >
          <Lock size={15} /> Privacy
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "safety"}
          className={`tab ${tab === "safety" ? "tab-active" : ""}`}
          onClick={() => setTab("safety")}
        >
          <Ban size={15} /> Safety &amp; Blocks ({blocks.length})
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={tab === "account"}
          className={`tab ${tab === "account" ? "tab-active" : ""}`}
          onClick={() => setTab("account")}
        >
          <ShieldAlert size={15} /> Account
        </button>
      </div>

      {loading ? (
        <div style={{ marginTop: "20px" }}>
          <ListSkeleton rows={4} />
        </div>
      ) : error && !userId ? (
        <div style={{ marginTop: "20px" }}>
          <ErrorState description={error} onRetry={loadSettings} />
        </div>
      ) : (
        <>
          {tab === "profile" ? (
            <form onSubmit={saveProfile} className={styles.panel}>
              <div className={styles.formGrid}>
                <div className="field">
                  <label htmlFor="s-name" className="label">Display name</label>
                  <input
                    id="s-name"
                    className="input"
                    value={displayName}
                    onChange={(e) => setDisplayName(e.target.value)}
                    required
                  />
                </div>
                <div className="field">
                  <label htmlFor="s-user" className="label">Username</label>
                  <input
                    id="s-user"
                    className="input mono"
                    value={username}
                    onChange={(e) => setUsername(e.target.value)}
                    required
                  />
                </div>
              </div>

              <div className="field">
                <label htmlFor="s-bio" className="label">Bio</label>
                <textarea
                  id="s-bio"
                  className="textarea"
                  value={bio}
                  maxLength={300}
                  onChange={(e) => setBio(e.target.value)}
                  placeholder="Share what kinds of conversations you enjoy."
                />
              </div>

              <div className="field">
                <span className="label">Spoken languages</span>
                <div className={styles.chipRow}>
                  {SUPPORTED_LANGUAGES.map((l) => {
                    const active = languages.includes(l.code);
                    return (
                      <button
                        key={l.code}
                        type="button"
                        className={`chip ${active ? "chip-active" : ""}`}
                        onClick={() =>
                          setLanguages((prev) =>
                            prev.includes(l.code)
                              ? prev.length > 1
                                ? prev.filter((c) => c !== l.code)
                                : prev
                              : [...prev, l.code],
                          )
                        }
                      >
                        {l.label}
                      </button>
                    );
                  })}
                </div>
              </div>

              {allTopics.length > 0 ? (
                <div className="field">
                  <span className="label">Interests</span>
                  <div className={styles.chipRow}>
                    {allTopics.map((t) => {
                      const active = interestIds.includes(t.id);
                      return (
                        <button
                          key={t.id}
                          type="button"
                          className={`chip ${active ? "chip-active" : ""}`}
                          onClick={() =>
                            setInterestIds((prev) =>
                              prev.includes(t.id)
                                ? prev.filter((id) => id !== t.id)
                                : [...prev, t.id],
                            )
                          }
                        >
                          {t.name}
                        </button>
                      );
                    })}
                  </div>
                </div>
              ) : null}

              <div className={styles.formGrid}>
                <div className="field">
                  <label htmlFor="s-theme" className="label">Theme preference</label>
                  <select
                    id="s-theme"
                    className="select"
                    value={themePref}
                    onChange={(e) => setThemePref(e.target.value as ThemePreference)}
                  >
                    <option value="system">System default</option>
                    <option value="light">Light (Warm Stone)</option>
                    <option value="dark">Dark (Charcoal Espresso)</option>
                  </select>
                </div>
                <div className="field">
                  <label htmlFor="s-tz" className="label">Timezone</label>
                  <input
                    id="s-tz"
                    className="input"
                    value={timezone}
                    onChange={(e) => setTimezone(e.target.value)}
                  />
                </div>
              </div>

              <div style={{ display: "flex", justifyContent: "flex-end" }}>
                <button type="submit" className="btn btn-primary" disabled={saving}>
                  {saving ? "Saving…" : "Save profile"}
                </button>
              </div>
            </form>
          ) : null}

          {tab === "privacy" ? (
            <form onSubmit={savePrivacy} className={styles.panel}>
              <div className={styles.formGrid}>
                <div className="field">
                  <label htmlFor="p-disc" className="label">Profile discoverability</label>
                  <select
                    id="p-disc"
                    className="select"
                    value={privacy.discoverability}
                    onChange={(e) =>
                      setPrivacy((p) => ({
                        ...p,
                        discoverability: e.target.value as Discoverability,
                      }))
                    }
                  >
                    <option value="community_members_only">
                      Shared community members only
                    </option>
                    <option value="members">All Hearth members</option>
                    <option value="hidden">Hidden</option>
                  </select>
                </div>

                <div className="field">
                  <label htmlFor="p-inv" className="label">Who can send invitations</label>
                  <select
                    id="p-inv"
                    className="select"
                    value={privacy.invitation_policy}
                    onChange={(e) =>
                      setPrivacy((p) => ({
                        ...p,
                        invitation_policy: e.target.value as InvitationPolicy,
                      }))
                    }
                  >
                    <option value="anyone_in_shared_community">
                      Anyone in a shared community
                    </option>
                    <option value="mutual_connections">Mutual connections only</option>
                    <option value="nobody">Nobody</option>
                  </select>
                </div>
              </div>

              <div>
                {[
                  { key: "show_online_status", label: "Show online status" },
                  { key: "default_mic_on", label: "Allow mic enabled when entering room lobby" },
                  { key: "default_camera_on", label: "Allow camera enabled when entering room lobby" },
                  { key: "notify_room_live", label: "Notify when community rooms go live" },
                  { key: "notify_invites", label: "Notify on invitations & acceptances" },
                  { key: "notify_join_approved", label: "Notify when join requests are approved" },
                  { key: "notify_new_messages", label: "Notify on discussion replies" },
                  { key: "notify_moderation", label: "Notify on account & moderation updates" },
                ].map((item) => {
                  const k = item.key as keyof typeof privacy;
                  return (
                    <label key={item.key} className={styles.toggleRow}>
                      <span className="text-body">{item.label}</span>
                      <input
                        type="checkbox"
                        checked={Boolean(privacy[k])}
                        onChange={(e) =>
                          setPrivacy((p) => ({ ...p, [k]: e.target.checked }))
                        }
                      />
                    </label>
                  );
                })}
              </div>

              <div style={{ display: "flex", justifyContent: "flex-end" }}>
                <button type="submit" className="btn btn-primary" disabled={saving}>
                  {saving ? "Saving…" : "Save privacy settings"}
                </button>
              </div>
            </form>
          ) : null}

          {tab === "safety" ? (
            <div className={styles.panel}>
              <div>
                <h2 className="text-card-title">Blocked members</h2>
                <p className="text-caption text-secondary" style={{ margin: "4px 0 0" }}>
                  Blocked members cannot invite you, view your profile, or message you. Blocking is silent and bidirectional.
                </p>
              </div>
              {blocks.length === 0 ? (
                <EmptyState
                  icon={<Ban size={20} />}
                  title="No blocked members"
                  description="You haven’t blocked anyone. You can block a member anytime from a community roster."
                />
              ) : (
                <div>
                  {blocks.map((b) => (
                    <div key={b.blocked_id} className={styles.blockRow}>
                      <div>
                        <strong>{b.blocked_profile?.display_name || "Blocked member"}</strong>
                        {b.blocked_profile?.username ? (
                          <span className="text-caption text-tertiary">
                            {" "}
                            @{b.blocked_profile.username}
                          </span>
                        ) : null}
                      </div>
                      <button
                        type="button"
                        className="btn btn-secondary btn-sm"
                        onClick={() => unblockUser(b.blocked_id)}
                      >
                        Unblock
                      </button>
                    </div>
                  ))}
                </div>
              )}
            </div>
          ) : null}

          {tab === "account" ? (
            <div className={styles.panel}>
              <form
                onSubmit={handleChangePassword}
                style={{ display: "flex", flexDirection: "column", gap: "12px" }}
              >
                <h2 className="text-card-title">Change password</h2>
                <div className="field" style={{ maxWidth: "380px" }}>
                  <label htmlFor="new-pw" className="label">New password</label>
                  <input
                    id="new-pw"
                    type="password"
                    className="input"
                    value={newPassword}
                    onChange={(e) => setNewPassword(e.target.value)}
                    placeholder="At least 8 characters"
                    minLength={8}
                    required
                  />
                </div>
                <div>
                  <button type="submit" className="btn btn-secondary btn-sm" disabled={saving}>
                    Update password
                  </button>
                </div>
              </form>

              <div style={{ borderTop: "1px solid var(--border-hairline)", paddingTop: "20px" }}>
                <h2 className="text-card-title">Export your data</h2>
                <p className="text-caption text-secondary" style={{ margin: "4px 0 12px" }}>
                  Download a minimal JSON snapshot of your profile, settings, interests, memberships, connections, and notifications.
                </p>
                <button
                  type="button"
                  className="btn btn-secondary btn-sm"
                  disabled={saving}
                  onClick={handleExportData}
                >
                  <Download size={15} /> Export JSON
                </button>
              </div>

              <div className={styles.dangerZone}>
                <h2 className="text-card-title" style={{ color: "var(--status-danger)" }}>
                  Delete account permanently
                </h2>
                <p className="text-caption" style={{ margin: 0 }}>
                  This immediately revokes your credentials, removes your personal data, preferences, connections, and invitations, and anonymizes your display name in past community threads.
                </p>
                <div>
                  <button
                    type="button"
                    className="btn btn-danger btn-sm"
                    onClick={() => setDeleteOpen(true)}
                  >
                    <Trash2 size={15} /> Delete my account
                  </button>
                </div>
              </div>
            </div>
          ) : null}
        </>
      )}

      <ConfirmModal
        open={deleteOpen}
        title="Permanently delete your Hearth account?"
        subtitle='Type "DELETE MY ACCOUNT" exactly below to confirm. This action cannot be undone.'
        confirmLabel="Permanently delete"
        danger
        busy={deleting}
        onConfirm={handleDeleteAccount}
        onClose={() => {
          setDeleteOpen(false);
          setDeletePhrase("");
        }}
      >
        <div className="field">
          <label htmlFor="delete-phrase" className="label">
            Confirmation phrase
          </label>
          <input
            id="delete-phrase"
            className="input mono"
            value={deletePhrase}
            onChange={(e) => setDeletePhrase(e.target.value)}
            placeholder="DELETE MY ACCOUNT"
            autoComplete="off"
          />
        </div>
      </ConfirmModal>
    </div>
  );
}

export default function SettingsPage() {
  return (
    <Suspense fallback={<div className="container-form page-section"><ListSkeleton rows={4} /></div>}>
      <SettingsContent />
    </Suspense>
  );
}
