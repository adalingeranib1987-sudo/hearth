"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useEffect, useState } from "react";
import { SetupRequiredState } from "@/components/StateViews";
import { isSupabaseClientConfigured } from "@/lib/env";
import { sanitizeRedirectPath } from "@/lib/security";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import { forgotPasswordSchema, signInSchema, signUpSchema } from "@/lib/validation";
import styles from "./auth.module.css";

type AuthMode = "signin" | "signup" | "forgot";

function AuthFormInner() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const nextPath = sanitizeRedirectPath(searchParams.get("next"), "/discover");
  const initialMode =
    searchParams.get("mode") === "signup"
      ? "signup"
      : searchParams.get("mode") === "forgot"
        ? "forgot"
        : "signin";

  const [mode, setMode] = useState<AuthMode>(initialMode);
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [busy, setBusy] = useState(false);
  const [googleBusy, setGoogleBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const configured = isSupabaseClientConfigured();

  useEffect(() => {
    const errParam = searchParams.get("error");
    if (errParam === "callback_failed") {
      setError("The verification link could not be completed. Please try signing in again.");
    } else if (errParam === "oauth_denied") {
      setError("Google sign-in was cancelled or denied. Please try again.");
    } else if (errParam === "account_suspended") {
      setError("This account is currently suspended due to a Community Guidelines violation.");
    } else if (errParam === "account_deleted") {
      setError("This account has been permanently deleted.");
    }
  }, [searchParams]);

  if (!configured) {
    return (
      <div className="container-form page-section">
        <SetupRequiredState
          service="Supabase Auth"
          missingKeys={["NEXT_PUBLIC_SUPABASE_URL", "NEXT_PUBLIC_SUPABASE_ANON_KEY"]}
          description="Sign up, sign in, and password reset use real Supabase Authentication. Add your project URL and anon key to web/.env.local to enable accounts."
        />
      </div>
    );
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setNotice(null);

    const supabase = createSupabaseBrowserClient();
    if (!supabase) {
      setError("Supabase client is not configured.");
      return;
    }

    setBusy(true);
    try {
      if (mode === "signin") {
        const parsed = signInSchema.safeParse({ email, password });
        if (!parsed.success) {
          setError(parsed.error.issues[0]?.message || "Check your sign-in details.");
          return;
        }
        const { data, error: signInErr } = await supabase.auth.signInWithPassword({
          email: parsed.data.email,
          password: parsed.data.password,
        });
        if (signInErr) {
          setError(signInErr.message);
          return;
        }

        // Check account status immediately for suspended-account gate
        if (data.user) {
          const { data: appUser } = await supabase
            .from("users")
            .select("account_status, suspended_until")
            .eq("id", data.user.id)
            .maybeSingle();

          if (appUser?.account_status === "suspended") {
            const activeSuspension =
              !appUser.suspended_until ||
              new Date(appUser.suspended_until).getTime() > Date.now();
            if (activeSuspension) {
              await supabase.auth.signOut();
              const until = appUser.suspended_until
                ? ` until ${new Date(appUser.suspended_until).toLocaleString()}`
                : "";
              setError(
                `This account is currently suspended${until} due to a Community Guidelines violation.`,
              );
              return;
            }
          }

          if (appUser?.account_status === "deleted") {
            await supabase.auth.signOut();
            setError("This account has been permanently deleted.");
            return;
          }

          const { data: profile } = await supabase
            .from("profiles")
            .select("onboarding_completed")
            .eq("user_id", data.user.id)
            .maybeSingle();

          if (profile && !profile.onboarding_completed) {
            router.push("/onboarding");
          } else {
            router.push(nextPath);
          }
          router.refresh();
        }
      } else if (mode === "signup") {
        const parsed = signUpSchema.safeParse({ email, password, displayName });
        if (!parsed.success) {
          setError(parsed.error.issues[0]?.message || "Check your registration details.");
          return;
        }
        const { data, error: signUpErr } = await supabase.auth.signUp({
          email: parsed.data.email,
          password: parsed.data.password,
          options: {
            data: { display_name: parsed.data.displayName },
            emailRedirectTo: `${window.location.origin}/auth/callback?next=/onboarding`,
          },
        });
        if (signUpErr) {
          setError(signUpErr.message);
          return;
        }
        if (data.session) {
          router.push("/onboarding");
          router.refresh();
        } else {
          setNotice(
            "Check your email inbox for a confirmation link to activate your Hearth account.",
          );
        }
      } else {
        const parsed = forgotPasswordSchema.safeParse({ email });
        if (!parsed.success) {
          setError(parsed.error.issues[0]?.message || "Enter a valid email address.");
          return;
        }
        const { error: resetErr } = await supabase.auth.resetPasswordForEmail(
          parsed.data.email,
          {
            redirectTo: `${window.location.origin}/auth/callback?next=/settings?tab=account`,
          },
        );
        if (resetErr) {
          setError(resetErr.message);
          return;
        }
        setNotice(
          "If an account exists for that email, a password reset link has been sent.",
        );
      }
    } catch {
      setError("Authentication request failed. Please check your connection and try again.");
    } finally {
      setBusy(false);
    }
  }

  async function handleGoogleSignIn() {
    setError(null);
    setNotice(null);
    const supabase = createSupabaseBrowserClient();
    if (!supabase) {
      setError("Supabase client is not configured.");
      return;
    }
    setGoogleBusy(true);
    try {
      const { error: oauthErr } = await supabase.auth.signInWithOAuth({
        provider: "google",
        options: {
          redirectTo: `${window.location.origin}/auth/callback?next=${encodeURIComponent(nextPath)}`,
          queryParams: {
            prompt: "select_account",
          },
        },
      });
      if (oauthErr) {
        setError(oauthErr.message);
        setGoogleBusy(false);
      }
    } catch {
      setError("Unable to start Google sign-in right now. Please try again.");
      setGoogleBusy(false);
    }
  }

  return (
    <div className={styles.wrapper}>
      <div className={styles.card}>
        <div className={styles.header}>
          <h1 className="text-page-title">
            {mode === "signin"
              ? "Welcome back"
              : mode === "signup"
                ? "Join Hearth"
                : "Reset your password"}
          </h1>
          <p className="text-body text-secondary" style={{ margin: 0 }}>
            {mode === "signin"
              ? "Sign in to return to your communities and scheduled rooms."
              : mode === "signup"
                ? "Create an account to join curated, moderated interest communities."
                : "Enter your email address and we’ll send you a reset link."}
          </p>
        </div>

        {error ? (
          <div className="banner banner-danger" role="alert">
            <span>{error}</span>
          </div>
        ) : null}

        {notice ? (
          <div className="banner banner-live" role="status">
            <span>{notice}</span>
          </div>
        ) : null}

        {mode !== "forgot" ? (
          <>
            <button
              type="button"
              id="google-signin-btn"
              className={styles.oauthBtn}
              onClick={handleGoogleSignIn}
              disabled={busy || googleBusy}
            >
              <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true">
                <path
                  fill="#4285F4"
                  d="M23.745 12.27c0-.7-.06-1.4-.19-2.07H12v4.51h6.6c-.29 1.52-1.14 2.82-2.4 3.68v3.05h3.88c2.27-2.09 3.665-5.17 3.665-9.17z"
                />
                <path
                  fill="#34A853"
                  d="M12 24c3.24 0 5.95-1.08 7.93-2.91l-3.88-3.05c-1.08.72-2.45 1.16-4.05 1.16-3.12 0-5.77-2.11-6.72-4.96H1.29v3.14C3.26 21.3 7.31 24 12 24z"
                />
                <path
                  fill="#FBBC05"
                  d="M5.28 14.24c-.24-.72-.38-1.49-.38-2.24s.14-1.52.38-2.24V6.62H1.29C.47 8.24 0 10.06 0 12s.47 3.76 1.29 5.38l3.99-3.14z"
                />
                <path
                  fill="#EA4335"
                  d="M12 4.75c1.77 0 3.35.61 4.6 1.8l3.42-3.42C17.95 1.19 15.24 0 12 0 7.31 0 3.26 2.7 1.29 6.62l3.99 3.14c.95-2.85 3.6-4.96 6.72-4.96z"
                />
              </svg>
              <span>{googleBusy ? "Redirecting to Google…" : "Continue with Google"}</span>
            </button>
            <div className={styles.orDivider}>or with email</div>
          </>
        ) : null}

        <form onSubmit={handleSubmit} className={styles.form} noValidate>
          {mode === "signup" ? (
            <div className="field">
              <label htmlFor="displayName" className="label">
                Display name
              </label>
              <input
                id="displayName"
                type="text"
                className="input"
                autoComplete="name"
                value={displayName}
                onChange={(e) => setDisplayName(e.target.value)}
                placeholder="Your name or preferred handle"
                required
              />
            </div>
          ) : null}

          <div className="field">
            <label htmlFor="email" className="label">
              Email address
            </label>
            <input
              id="email"
              type="email"
              className="input"
              autoComplete="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              placeholder="you@example.com"
              required
            />
          </div>

          {mode !== "forgot" ? (
            <div className="field">
              <label htmlFor="password" className="label">
                Password
              </label>
              <input
                id="password"
                type="password"
                className="input"
                autoComplete={mode === "signup" ? "new-password" : "current-password"}
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="At least 8 characters"
                required
              />
            </div>
          ) : null}

          {mode === "signin" ? (
            <div className={styles.linksRow}>
              <button
                type="button"
                className={styles.textBtn}
                onClick={() => {
                  setMode("forgot");
                  setError(null);
                  setNotice(null);
                }}
              >
                Forgot password?
              </button>
            </div>
          ) : null}

          <button type="submit" className="btn btn-primary" disabled={busy}>
            {busy
              ? "Please wait…"
              : mode === "signin"
                ? "Sign in"
                : mode === "signup"
                  ? "Create account"
                  : "Send reset link"}
          </button>
        </form>

        <div className={styles.divider}>
          {mode === "signin" ? (
            <>
              New to Hearth?{" "}
              <button
                type="button"
                className={styles.textBtn}
                onClick={() => {
                  setMode("signup");
                  setError(null);
                  setNotice(null);
                }}
              >
                Create an account
              </button>
            </>
          ) : (
            <>
              Already have an account?{" "}
              <button
                type="button"
                className={styles.textBtn}
                onClick={() => {
                  setMode("signin");
                  setError(null);
                  setNotice(null);
                }}
              >
                Sign in
              </button>
            </>
          )}
          <div style={{ marginTop: "10px", fontSize: "0.75rem", color: "var(--text-tertiary)" }}>
            By continuing, you agree to follow our{" "}
            <Link href="/guidelines" style={{ textDecoration: "underline" }}>
              Community Guidelines
            </Link>
            .
          </div>
        </div>
      </div>
    </div>
  );
}

export default function AuthPage() {
  return (
    <Suspense fallback={<div className="container-form page-section"><div className="skeleton" style={{ height: "380px" }} /></div>}>
      <AuthFormInner />
    </Suspense>
  );
}
