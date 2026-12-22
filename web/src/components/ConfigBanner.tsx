"use client";

import { AlertTriangle, X } from "lucide-react";
import { useState } from "react";
import styles from "./ConfigBanner.module.css";

interface ConfigBannerProps {
  supabaseConfigured: boolean;
  livekitConfigured: boolean;
}

export function ConfigBanner({
  supabaseConfigured,
  livekitConfigured,
}: ConfigBannerProps) {
  const [dismissed, setDismissed] = useState(false);

  if (dismissed || (supabaseConfigured && livekitConfigured)) {
    return null;
  }

  const missing: string[] = [];
  if (!supabaseConfigured) {
    missing.push("NEXT_PUBLIC_SUPABASE_URL", "NEXT_PUBLIC_SUPABASE_ANON_KEY");
  }
  if (!livekitConfigured) {
    missing.push("LIVEKIT_URL", "LIVEKIT_API_KEY", "LIVEKIT_API_SECRET");
  }

  return (
    <div className={styles.banner} role="status" aria-live="polite">
      <div className={styles.inner}>
        <div className={styles.message}>
          <AlertTriangle size={16} className={styles.icon} aria-hidden="true" />
          <span>
            <strong>Setup required:</strong>{" "}
            {!supabaseConfigured
              ? "Supabase is not configured — authentication and database actions are disabled until you populate "
              : "LiveKit video credentials are not configured — live video rooms require "}
            <span className={styles.keys}>
              {missing.map((key) => (
                <code key={key} className={styles.keyCode}>
                  {key}
                </code>
              ))}
            </span>{" "}
            in <code className={styles.keyCode}>web/.env.local</code>.
          </span>
        </div>
        <button
          type="button"
          className={styles.dismiss}
          onClick={() => setDismissed(true)}
          aria-label="Dismiss setup notice"
        >
          <X size={16} />
        </button>
      </div>
    </div>
  );
}
