import { ShieldCheck } from "lucide-react";
import Link from "next/link";
import { CANONICAL_PLATFORM_GUIDELINES } from "@/lib/constants";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import type { GuidelinesDocument } from "@/lib/types";
import styles from "./guidelines.module.css";

export const dynamic = "force-dynamic";

export default async function GuidelinesPage() {
  let doc: GuidelinesDocument | null = null;
  let source: "database" | "canonical-fallback" = "canonical-fallback";

  const supabase = await createSupabaseServerClient();
  if (supabase) {
    const { data } = await supabase
      .from("guidelines_documents")
      .select("id, version, title, body_markdown, published_at, is_current")
      .eq("is_current", true)
      .maybeSingle();
    if (data) {
      doc = data as GuidelinesDocument;
      source = "database";
    }
  }

  return (
    <div className="container-form page-section">
      <div style={{ marginBottom: "20px", display: "flex", flexDirection: "column", gap: "8px" }}>
        <div style={{ display: "flex", alignItems: "center", gap: "8px", flexWrap: "wrap" }}>
          <span className="badge badge-live">
            <ShieldCheck size={13} /> Version {doc?.version || CANONICAL_PLATFORM_GUIDELINES.version}
          </span>
          {source === "canonical-fallback" ? (
            <span className="badge badge-warn">
              Canonical baseline (DB not connected)
            </span>
          ) : (
            <span className="badge badge-neutral">Live from database</span>
          )}
        </div>
        <h1 className="text-page-title">
          {doc?.title || CANONICAL_PLATFORM_GUIDELINES.title}
        </h1>
        <p className="text-body text-secondary" style={{ margin: 0 }}>
          Clear expectations that keep every Hearth community calm, respectful, and welcoming.
        </p>
      </div>

      <article className={styles.article}>
        {doc?.body_markdown ? (
          <div style={{ whiteSpace: "pre-wrap", lineHeight: 1.7, fontSize: "0.9375rem" }}>
            {doc.body_markdown}
          </div>
        ) : (
          CANONICAL_PLATFORM_GUIDELINES.sections.map((section) => (
            <section key={section.heading} className={styles.section}>
              <h2>{section.heading}</h2>
              <p>{section.body}</p>
            </section>
          ))
        )}

        <div
          style={{
            borderTop: "1px solid var(--border-hairline)",
            paddingTop: "20px",
            display: "flex",
            flexWrap: "wrap",
            gap: "12px",
            justifyContent: "space-between",
            alignItems: "center",
          }}
        >
          <span className="text-caption text-tertiary">
            Published: {doc?.published_at ? new Date(doc.published_at).toLocaleDateString() : CANONICAL_PLATFORM_GUIDELINES.publishedAt}
          </span>
          <Link href="/discover" className="btn btn-primary btn-sm">
            Explore communities
          </Link>
        </div>
      </article>
    </div>
  );
}
