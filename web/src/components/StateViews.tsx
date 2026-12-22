import { AlertCircle, Inbox, RefreshCw, ShieldAlert, Wrench } from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";
import styles from "./StateViews.module.css";

export function EmptyState({
  icon,
  title,
  description,
  action,
}: {
  icon?: ReactNode;
  title: string;
  description: string;
  action?: ReactNode;
}) {
  return (
    <div className={styles.stateBox}>
      <div className={styles.iconWrap} aria-hidden="true">
        {icon ?? <Inbox size={22} />}
      </div>
      <h3 className={styles.title}>{title}</h3>
      <p className={styles.description}>{description}</p>
      {action ? <div className={styles.actions}>{action}</div> : null}
    </div>
  );
}

export function ErrorState({
  title = "We couldn’t load this right now",
  description,
  onRetry,
  action,
}: {
  title?: string;
  description: string;
  onRetry?: () => void;
  action?: ReactNode;
}) {
  return (
    <div className={styles.stateBox} role="alert">
      <div className={`${styles.iconWrap} ${styles.iconDanger}`} aria-hidden="true">
        <AlertCircle size={22} />
      </div>
      <h3 className={styles.title}>{title}</h3>
      <p className={styles.description}>{description}</p>
      <div className={styles.actions}>
        {onRetry ? (
          <button type="button" className="btn btn-secondary" onClick={onRetry}>
            <RefreshCw size={16} />
            Retry
          </button>
        ) : null}
        {action}
      </div>
    </div>
  );
}

export function SetupRequiredState({
  service = "Supabase",
  missingKeys = ["NEXT_PUBLIC_SUPABASE_URL", "NEXT_PUBLIC_SUPABASE_ANON_KEY"],
  description,
  onRetry,
}: {
  service?: string;
  missingKeys?: string[];
  description?: string;
  onRetry?: () => void;
}) {
  return (
    <div className={styles.stateBox} role="status">
      <div className={styles.iconWrap} aria-hidden="true">
        <Wrench size={22} />
      </div>
      <h3 className={styles.title}>{service} connection not configured</h3>
      <p className={styles.description}>
        {description ??
          `This feature connects to a real ${service} backend. No mock accounts, simulated messages, or fake video rooms are used. Add the required keys to web/.env.local and restart the server.`}
      </p>
      <div
        style={{
          display: "flex",
          flexWrap: "wrap",
          gap: "8px",
          justifyContent: "center",
          marginTop: "4px",
        }}
      >
        {missingKeys.map((k) => (
          <code
            key={k}
            className="mono"
            style={{
              padding: "4px 8px",
              borderRadius: "6px",
              background: "var(--bg-subtle)",
              border: "1px solid var(--border-hairline)",
            }}
          >
            {k}
          </code>
        ))}
      </div>
      <div className={styles.actions}>
        {onRetry ? (
          <button type="button" className="btn btn-secondary" onClick={onRetry}>
            <RefreshCw size={16} />
            Check again
          </button>
        ) : null}
        <Link href="/guidelines" className="btn btn-primary">
          Read Guidelines
        </Link>
      </div>
    </div>
  );
}

export function ForbiddenState({
  title = "Access restricted",
  description = "You don’t have permission to view this page.",
  backHref = "/discover",
  backLabel = "Return to Discover",
}: {
  title?: string;
  description?: string;
  backHref?: string;
  backLabel?: string;
}) {
  return (
    <div className={styles.stateBox} role="alert">
      <div className={`${styles.iconWrap} ${styles.iconDanger}`} aria-hidden="true">
        <ShieldAlert size={22} />
      </div>
      <h2 className={styles.title}>{title}</h2>
      <p className={styles.description}>{description}</p>
      <div className={styles.actions}>
        <Link href={backHref} className="btn btn-primary">
          {backLabel}
        </Link>
      </div>
    </div>
  );
}
