"use client";

import {
  Compass,
  Flame,
  Inbox,
  LogOut,
  Radio,
  Settings,
  Shield,
  Users,
} from "lucide-react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useState, type ReactNode } from "react";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";
import type { PlatformRole } from "@/lib/types";
import styles from "./AppShell.module.css";
import { ConfigBanner } from "./ConfigBanner";
import { ThemeToggle } from "./ThemeToggle";

interface AppShellProps {
  children: ReactNode;
  supabaseConfigured: boolean;
  livekitConfigured: boolean;
}

export function AppShell({
  children,
  supabaseConfigured,
  livekitConfigured,
}: AppShellProps) {
  const pathname = usePathname();
  const router = useRouter();
  const [userId, setUserId] = useState<string | null>(null);
  const [platformRole, setPlatformRole] = useState<PlatformRole>("user");
  const [unreadCount, setUnreadCount] = useState(0);

  // Video rooms use a focused full-viewport shell without the footer
  const isVideoRoom = pathname.startsWith("/rooms/");

  useEffect(() => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    let mounted = true;

    async function loadSession() {
      if (!supabase) return;
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!mounted) return;

      if (!user) {
        setUserId(null);
        setPlatformRole("user");
        setUnreadCount(0);
        return;
      }

      setUserId(user.id);
      const [{ data: appUser }, { count }] = await Promise.all([
        supabase
          .from("users")
          .select("platform_role")
          .eq("id", user.id)
          .maybeSingle(),
        supabase
          .from("notifications")
          .select("id", { count: "exact", head: true })
          .eq("user_id", user.id)
          .is("read_at", null),
      ]);

      if (!mounted) return;
      setPlatformRole((appUser?.platform_role as PlatformRole) || "user");
      setUnreadCount(count ?? 0);
    }

    loadSession();

    const { data: sub } = supabase.auth.onAuthStateChange(() => {
      loadSession();
    });

    return () => {
      mounted = false;
      sub.subscription.unsubscribe();
    };
  }, [pathname]);

  const isModerator =
    platformRole === "platform_moderator" || platformRole === "platform_admin";

  async function handleSignOut() {
    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      await supabase.auth.signOut();
    }
    setUserId(null);
    setPlatformRole("user");
    router.push("/");
    router.refresh();
  }

  function isActive(href: string) {
    if (href === "/") return pathname === "/";
    return pathname === href || pathname.startsWith(`${href}/`);
  }

  return (
    <div className={styles.shell}>
      <header className={styles.header}>
        <div className={styles.headerInner}>
          <Link href="/" className={styles.brand} aria-label="Hearth Home">
            <span className={styles.brandMark} aria-hidden="true">
              <Flame size={16} />
            </span>
            <span>Hearth</span>
          </Link>

          <nav className={styles.desktopNav} aria-label="Primary navigation">
            <Link
              href="/lounge"
              className={`${styles.navLink} ${isActive("/lounge") ? styles.navLinkActive : ""}`}
            >
              <Radio size={16} />
              Lounge
            </Link>
            <Link
              href="/discover"
              className={`${styles.navLink} ${isActive("/discover") ? styles.navLinkActive : ""}`}
            >
              <Compass size={16} />
              Discover
            </Link>
            <Link
              href="/communities"
              className={`${styles.navLink} ${isActive("/communities") ? styles.navLinkActive : ""}`}
            >
              <Users size={16} />
              Communities
            </Link>
            <Link
              href="/inbox"
              className={`${styles.navLink} ${isActive("/inbox") ? styles.navLinkActive : ""}`}
            >
              <Inbox size={16} />
              Inbox
              {unreadCount > 0 ? (
                <span className={styles.unreadDot} aria-label={`${unreadCount} unread`}>
                  {unreadCount > 99 ? "99+" : unreadCount}
                </span>
              ) : null}
            </Link>
            <Link
              href="/guidelines"
              className={`${styles.navLink} ${isActive("/guidelines") ? styles.navLinkActive : ""}`}
            >
              Guidelines
            </Link>
            {isModerator ? (
              <Link
                href="/admin"
                className={`${styles.navLink} ${isActive("/admin") ? styles.navLinkActive : ""}`}
              >
                <Shield size={16} />
                Admin
              </Link>
            ) : null}
          </nav>

          <div className={styles.actions}>
            <ThemeToggle />
            {userId ? (
              <>
                <Link
                  href="/settings"
                  className="btn btn-ghost btn-icon"
                  aria-label="Settings"
                  title="Settings"
                >
                  <Settings size={18} />
                </Link>
                <button
                  type="button"
                  onClick={handleSignOut}
                  className="btn btn-secondary btn-sm"
                >
                  <LogOut size={15} />
                  <span>Sign out</span>
                </button>
              </>
            ) : (
              <Link href="/auth" className="btn btn-primary btn-sm">
                Sign in
              </Link>
            )}
          </div>
        </div>
      </header>

      <ConfigBanner
        supabaseConfigured={supabaseConfigured}
        livekitConfigured={livekitConfigured}
      />

      <main className={styles.main}>{children}</main>

      {!isVideoRoom ? (
        <footer className={styles.footer}>
          <div className={styles.footerInner}>
            <span>© {new Date().getFullYear()} Hearth — Safety-first interest communities.</span>
            <div className={styles.footerLinks}>
              <Link href="/discover">Discover</Link>
              <Link href="/guidelines">Community Guidelines</Link>
              <Link href="/settings">Privacy &amp; Account</Link>
              <Link href="/api/health">Health Status</Link>
            </div>
          </div>
        </footer>
      ) : null}

      <nav className={styles.bottomNav} aria-label="Mobile navigation">
        <Link
          href="/lounge"
          className={`${styles.bottomNavItem} ${isActive("/lounge") ? styles.bottomNavItemActive : ""}`}
        >
          <Radio size={20} />
          <span>Lounge</span>
        </Link>
        <Link
          href="/discover"
          className={`${styles.bottomNavItem} ${isActive("/discover") ? styles.bottomNavItemActive : ""}`}
        >
          <Compass size={20} />
          <span>Discover</span>
        </Link>
        <Link
          href="/communities"
          className={`${styles.bottomNavItem} ${isActive("/communities") ? styles.bottomNavItemActive : ""}`}
        >
          <Users size={20} />
          <span>Communities</span>
        </Link>
        <Link
          href="/inbox"
          className={`${styles.bottomNavItem} ${isActive("/inbox") ? styles.bottomNavItemActive : ""}`}
        >
          <Inbox size={20} />
          <span>Inbox</span>
        </Link>
        <Link
          href="/settings"
          className={`${styles.bottomNavItem} ${isActive("/settings") ? styles.bottomNavItemActive : ""}`}
        >
          <Settings size={20} />
          <span>Profile</span>
        </Link>
      </nav>
    </div>
  );
}
