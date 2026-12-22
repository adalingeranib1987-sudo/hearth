import {
  ArrowRight,
  CheckCircle2,
  Compass,
  Handshake,
  ShieldCheck,
  Video,
  XCircle,
} from "lucide-react";
import Link from "next/link";
import { getServerIntegrationStatus } from "@/lib/env";
import styles from "./page.module.css";

export const dynamic = "force-dynamic";

const EXAMPLE_THEMES = [
  {
    title: "Evening Literature Salons",
    format: "Small-group reading circles",
    description:
      "Weekly moderated video conversations discussing essays, translations, and contemporary fiction with thoughtful pacing.",
    image: "/images/books.jpg",
    alt: "Warm sunlit wooden table with open books and tea cups ready for a reading discussion",
  },
  {
    title: "Design & Craft Roundtables",
    format: "Peer critiques & studio talks",
    description:
      "Structured rooms where industrial designers, writers, and engineers share work in progress without algorithmic noise.",
    image: "/images/salon.jpg",
    alt: "Cozy modern editorial salon interior with warm lighting and natural textures",
  },
  {
    title: "Trail & Field Journals",
    format: "Local & language-based groups",
    description:
      "Gather by region and spoken language to plan weekend walks, share field photography, and meet regulars intentionally.",
    image: "/images/trails.jpg",
    alt: "Scenic mountain hiking trail in warm golden morning light",
  },
];

export default function HomePage() {
  const status = getServerIntegrationStatus();

  return (
    <>
      <section className={styles.hero}>
        <div className="container">
          <div className={styles.heroGrid}>
            <div>
              <div className={styles.eyebrow}>
                <span className="live-dot" aria-hidden="true" />
                <span>Safety-first interest communities</span>
              </div>
              <h1 className={styles.heroTitle}>
                Thoughtful rooms for people who care about the same things.
              </h1>
              <p className={styles.heroLead}>
                Hearth replaces anonymous stranger roulette with curated, moderated
                communities. Join by language and shared interest, talk in calm group
                video rooms, and build connections only through explicit consent.
              </p>
              <div className={styles.ctaRow}>
                <Link href="/auth?mode=signup" className="btn btn-primary">
                  Create your account
                  <ArrowRight size={17} />
                </Link>
                <Link href="/discover" className="btn btn-secondary">
                  <Compass size={17} />
                  Explore communities
                </Link>
              </div>
              <p className={styles.heroNote}>
                Mic &amp; camera always default off in the lobby. Zero recordings by default.
                Read our{" "}
                <Link
                  href="/guidelines"
                  style={{ color: "var(--accent-primary)", fontWeight: 600 }}
                >
                  Community Guidelines
                </Link>
                .
              </p>
            </div>

            <div className={styles.heroMedia}>
              <img
                src="/images/salon.jpg"
                alt="A warm, calm salon interior designed for thoughtful group conversation"
              />
            </div>
          </div>
        </div>
      </section>

      <section className={`${styles.section} ${styles.sectionAlt}`}>
        <div className="container">
          <div className={styles.sectionHeader}>
            <h2 className={styles.sectionTitle}>Built around real safety guarantees</h2>
            <p className={styles.sectionDesc}>
              Every boundary is enforced server-side in PostgreSQL Row Level Security and
              zero-trust LiveKit token grants—not hidden behind cosmetic flags.
            </p>
          </div>

          <div className={styles.pillarsGrid}>
            <article className={styles.pillarCard}>
              <div className={styles.pillarIcon} aria-hidden="true">
                <ShieldCheck size={20} />
              </div>
              <h3 className={styles.pillarTitle}>No anonymous stranger matching</h3>
              <p className={styles.pillarText}>
                You never get dropped into random 1:1 chats. Every video room belongs to a
                community with visible guidelines, member roles, and active host oversight.
              </p>
            </article>

            <article className={styles.pillarCard}>
              <div className={styles.pillarIcon} aria-hidden="true">
                <Video size={20} />
              </div>
              <h3 className={styles.pillarTitle}>Moderated video rooms</h3>
              <p className={styles.pillarText}>
                Pre-join lobbies default your camera and microphone off. Hosts and
                moderators can mute, remove disruptive participants, lock rooms, or close a
                session immediately with an immutable audit trail.
              </p>
            </article>

            <article className={styles.pillarCard}>
              <div className={styles.pillarIcon} aria-hidden="true">
                <Handshake size={20} />
              </div>
              <h3 className={styles.pillarTitle}>Consent-based connections</h3>
              <p className={styles.pillarText}>
                Direct connections require an explicit invitation and acceptance. Blocking
                is silent, bidirectional, and immediately stops messages, invites, and
                unwarned room overlaps.
              </p>
            </article>
          </div>
        </div>
      </section>

      <section className={styles.section}>
        <div className="container">
          <div className={styles.sectionHeader}>
            <h2 className={styles.sectionTitle}>Formats designed for real conversation</h2>
            <p className={styles.sectionDesc}>
              Sample community formats you can create or host once your Hearth backend is
              connected. (Illustrative examples—live communities load directly from Supabase.)
            </p>
          </div>

          <div className={styles.showcaseGrid}>
            {EXAMPLE_THEMES.map((item) => (
              <article key={item.title} className={styles.showcaseCard}>
                <div className={styles.showcaseImgWrap}>
                  <img src={item.image} alt={item.alt} />
                </div>
                <div className={styles.showcaseBody}>
                  <div className={styles.showcaseMeta}>
                    <span className="badge badge-neutral">{item.format}</span>
                  </div>
                  <h3 className="text-card-title">{item.title}</h3>
                  <p className="text-body text-secondary" style={{ margin: 0, fontSize: "0.875rem" }}>
                    {item.description}
                  </p>
                </div>
              </article>
            ))}
          </div>
        </div>
      </section>

      <section className={`${styles.section} ${styles.sectionAlt}`}>
        <div className="container">
          <div className={styles.statusCard}>
            <div>
              <h2 className={styles.sectionTitle} style={{ marginBottom: "8px" }}>
                Honest integration readiness
              </h2>
              <p className={styles.sectionDesc} style={{ marginBottom: "16px" }}>
                Hearth reports live environment status from{" "}
                <code className="mono">/api/health</code> without leaking credentials or
                faking backend responses.
              </p>
              <Link href="/api/health" className="btn btn-secondary btn-sm">
                Inspect /api/health JSON
              </Link>
            </div>

            <div className={styles.statusList}>
              <div className={styles.statusItem}>
                <span>Supabase Auth &amp; Database</span>
                <span
                  className={
                    status.supabaseAuthConfigured ? "badge badge-live" : "badge badge-warn"
                  }
                >
                  {status.supabaseAuthConfigured ? (
                    <>
                      <CheckCircle2 size={13} /> Configured
                    </>
                  ) : (
                    <>
                      <XCircle size={13} /> Env required
                    </>
                  )}
                </span>
              </div>

              <div className={styles.statusItem}>
                <span>LiveKit Video SFU</span>
                <span
                  className={
                    status.livekitConfigured ? "badge badge-live" : "badge badge-warn"
                  }
                >
                  {status.livekitConfigured ? (
                    <>
                      <CheckCircle2 size={13} /> Configured
                    </>
                  ) : (
                    <>
                      <XCircle size={13} /> Env required
                    </>
                  )}
                </span>
              </div>

              <div className={styles.statusItem}>
                <span>Push Notifications (FCM)</span>
                <span
                  className={
                    status.fcmConfigured ? "badge badge-live" : "badge badge-neutral"
                  }
                >
                  {status.fcmConfigured ? (
                    <>
                      <CheckCircle2 size={13} /> Configured
                    </>
                  ) : (
                    "Optional"
                  )}
                </span>
              </div>
            </div>
          </div>
        </div>
      </section>
    </>
  );
}
