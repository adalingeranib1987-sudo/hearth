"use client";

import { Flag, X } from "lucide-react";
import { useEffect, useState } from "react";
import { REPORT_REASONS } from "@/lib/constants";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type { ReportTargetType } from "@/lib/types";
import { submitReportSchema } from "@/lib/validation";
import styles from "./Modal.module.css";

interface ReportModalProps {
  open: boolean;
  targetType: ReportTargetType;
  targetId: string;
  targetLabel?: string;
  onClose: () => void;
  onSubmitted?: (reportId: string) => void;
}

export function ReportModal({
  open,
  targetType,
  targetId,
  targetLabel,
  onClose,
  onSubmitted,
}: ReportModalProps) {
  const [reason, setReason] = useState<string>(REPORT_REASONS[0].value);
  const [details, setDetails] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [successId, setSuccessId] = useState<string | null>(null);

  useEffect(() => {
    if (!open) {
      setError(null);
      setSuccessId(null);
      setDetails("");
      setReason(REPORT_REASONS[0].value);
    }
  }, [open]);

  useEffect(() => {
    if (!open) return;
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") onClose();
    }
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [open, onClose]);

  if (!open) return null;

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);

    const parsed = submitReportSchema.safeParse({
      targetType,
      targetId,
      reason,
      details: details.trim() || undefined,
    });

    if (!parsed.success) {
      setError(parsed.error.issues[0]?.message || "Please check your report details.");
      return;
    }

    const supabase = createSupabaseBrowserClient();
    if (!supabase) {
      setError("Supabase is not configured. Reports require a live database connection.");
      return;
    }

    setBusy(true);
    try {
      const { data, error: rpcErr } = await supabase.rpc("submit_report", {
        p_target_type: parsed.data.targetType,
        p_target_id: parsed.data.targetId,
        p_reason: parsed.data.reason,
        p_details: parsed.data.details ?? null,
      });

      if (rpcErr) {
        setError(rpcErr.message);
        return;
      }

      const id =
        data && typeof data === "object" && "id" in data
          ? String((data as { id?: unknown }).id ?? "submitted")
          : typeof data === "string"
            ? data
            : "submitted";
      setSuccessId(id);
      onSubmitted?.(id);
    } catch {
      setError("Could not submit report right now. Please try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div
      className={styles.backdrop}
      role="dialog"
      aria-modal="true"
      aria-labelledby="report-modal-title"
      onClick={(e) => {
        if (e.target === e.currentTarget && !busy) onClose();
      }}
    >
      <div className={styles.dialog}>
        <div className={styles.header}>
          <div>
            <h2 id="report-modal-title" className={styles.title}>
              <Flag size={16} style={{ marginRight: 6, verticalAlign: "-2px" }} />
              Submit a report
            </h2>
            <p className={styles.subtitle}>
              {targetLabel
                ? `Reporting ${targetType}: ${targetLabel}`
                : `Reporting this ${targetType} to Hearth moderators.`}
            </p>
          </div>
          <button
            type="button"
            className="btn btn-ghost btn-icon"
            onClick={onClose}
            disabled={busy}
            aria-label="Close report dialog"
          >
            <X size={18} />
          </button>
        </div>

        {successId ? (
          <div style={{ display: "flex", flexDirection: "column", gap: "12px" }}>
            <div className="banner banner-live">
              <span>
                Thank you. Your report has been added to the audited moderation queue.
                Reference ID: <code className="mono">{successId.slice(0, 8)}</code>
              </span>
            </div>
            <div className={styles.footer}>
              <button type="button" className="btn btn-primary" onClick={onClose}>
                Done
              </button>
            </div>
          </div>
        ) : (
          <form onSubmit={handleSubmit} style={{ display: "flex", flexDirection: "column", gap: "16px" }}>
            {error ? (
              <div className="banner banner-danger" role="alert">
                {error}
              </div>
            ) : null}

            <div className="field">
              <label htmlFor="report-reason" className="label">
                Reason
              </label>
              <select
                id="report-reason"
                className="select"
                value={reason}
                onChange={(e) => setReason(e.target.value)}
              >
                {REPORT_REASONS.map((r) => (
                  <option key={r.value} value={r.value}>
                    {r.label}
                  </option>
                ))}
              </select>
            </div>

            <div className="field">
              <label htmlFor="report-details" className="label">
                Additional context (optional)
              </label>
              <textarea
                id="report-details"
                className="textarea"
                maxLength={1000}
                value={details}
                onChange={(e) => setDetails(e.target.value)}
                placeholder="Share concise factual context to help moderators review quickly."
              />
              <span className="field-hint">
                Your identity is kept private from the reported member.
              </span>
            </div>

            <div className={styles.footer}>
              <button
                type="button"
                className="btn btn-secondary"
                onClick={onClose}
                disabled={busy}
              >
                Cancel
              </button>
              <button type="submit" className="btn btn-danger" disabled={busy}>
                {busy ? "Submitting…" : "Submit report"}
              </button>
            </div>
          </form>
        )}
      </div>
    </div>
  );
}
