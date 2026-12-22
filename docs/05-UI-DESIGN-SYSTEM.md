# Hearth — UI Design System

**Brand Direction:** Warm Editorial Salon — calm, human, trustworthy, accessible  
**Platforms:** Shared token architecture across Web (Vanilla CSS custom properties) and Flutter (Material 3 `ThemeExtension` + `ColorScheme`)

---

## 1. Color Tokens

### Light Theme (Default)
| Token | Hex | Usage |
| :--- | :--- | :--- |
| `--bg-canvas` | `#FAF9F7` | Primary app background (warm off-white stone) |
| `--bg-surface` | `#FFFFFF` | Cards, panels, modals, sheets |
| `--bg-subtle` | `#F2EFE9` | Secondary surfaces, input fills, pills, hover states |
| `--border-hairline` | `#E4DFD5` | Dividers, subtle card outlines |
| `--border-strong` | `#CFC7B9` | Focused outlines, structural separators |
| `--text-primary` | `#1C1A17` | Headings, body copy (15.4:1 on canvas) |
| `--text-secondary` | `#57524A` | Descriptions, metadata (7.1:1 on canvas) |
| `--text-tertiary` | `#767067` | Placeholders, timestamps (4.8:1 on surface) |
| `--accent-primary` | `#B2462E` | Primary CTA, active tab, key highlights (5.4:1 w/ white) |
| `--accent-primary-hover` | `#953823` | Primary hover state |
| `--accent-primary-soft` | `#F9EBE7` | Subtle active chip background |
| `--status-live` | `#246A56` | Live room indicator, verified, online, success |
| `--status-live-soft` | `#E6F2EE` | Live badge background |
| `--status-warn` | `#9A5A0A` | Pending requests, reconnect state, warnings |
| `--status-warn-soft` | `#FCF2E3` | Warning banner background |
| `--status-danger` | `#A42828` | Errors, kick/ban, delete account, mute-off alerts |
| `--status-danger-soft` | `#FCEBEB` | Error banner background |

### Dark Theme
| Token | Hex | Usage |
| :--- | :--- | :--- |
| `--bg-canvas` | `#131210` | Primary app background |
| `--bg-surface` | `#1C1A18` | Cards, panels, sheets |
| `--bg-subtle` | `#252320` | Input fills, muted pills |
| `--border-hairline` | `#312E29` | Dividers, subtle card outlines |
| `--border-strong` | `#47423B` | Active outlines |
| `--text-primary` | `#F3F0EA` | Primary text |
| `--text-secondary` | `#ABA59B` | Secondary text |
| `--text-tertiary` | `#847E75` | Timestamps, muted labels |
| `--accent-primary` | `#DA6C52` | Primary action |
| `--accent-primary-hover` | `#E58068` | Hover |
| `--accent-primary-soft` | `#34201B` | Soft tint |
| `--status-live` | `#48A88D` | Live indicator |
| `--status-live-soft` | `#172B25` | Live chip |
| `--status-warn` | `#E09A43` | Pending/warning |
| `--status-warn-soft` | `#2E2315` | Warning tint |
| `--status-danger` | `#E06464` | Destructive/error |
| `--status-danger-soft` | `#311A1A` | Danger tint |

*(Deliberately avoids cliché purple-on-dark, neon borders, glowing outlines, and grid overlays.)*

---

## 2. Typography

- **Primary Font:** `Plus Jakarta Sans` (Web via Google Fonts / Next Font; Flutter bundled or `google_fonts`) with fallback `system-ui, -apple-system, sans-serif`.
- **Mono Font:** `JetBrains Mono` for room codes / audit IDs only.
- **Scale:**
  - Display / Hero: `2.5rem` (40px) desktop / `2rem` (32px) mobile, weight 700, tracking `-0.025em`, line-height `1.12`.
  - Page Title (`h1`): `1.75rem` (28px), weight 700, tracking `-0.02em`.
  - Section Title (`h2`): `1.25rem` (20px), weight 600, tracking `-0.015em`.
  - Card Title (`h3`): `1rem` (16px), weight 600, line-height `1.35`.
  - Body: `0.9375rem` (15px), weight 400, line-height `1.55`.
  - Caption / Meta: `0.8125rem` (13px), weight 500, line-height `1.4`.
  - Micro Label: `0.75rem` (12px), weight 600, tracking `0.02em`.

---

## 3. Spacing, Radius & Elevation

- **Spacing Grid:** 4px base (`4, 8, 12, 16, 20, 24, 32, 40, 48, 64`).
- **Radius:** Small controls `8px`, Cards/Inputs `12px`, Modals/Video tiles `16px`, Chips/Avatars `9999px`.
- **Shadows (Light Theme only; Dark uses border contrast):**
  - `--shadow-sm`: `0 1px 2px rgba(28, 26, 23, 0.05)`
  - `--shadow-md`: `0 6px 20px rgba(28, 26, 23, 0.07)`
- **Max Content Width:** `1200px` main app, `720px` focused onboarding/forms, `1440px` video room & admin console.

---

## 4. Core Component Inventory

1. **Navigation Shell:** Top header on web (`<= 768px` switches to compact bottom bar); Material 3 bottom `NavigationBar` on Flutter (`Discover`, `Communities`, `Inbox`, `Profile` + `Admin` only for moderators on web).
2. **Buttons:** `primary`, `secondary`, `ghost`, `danger`, `icon` — minimum `44×44px` touch targets, loading spinner state, disabled state.
3. **Community Card:** 16:9 warm cover image (no emoji clutter), title, concise 2-line description, language pill, 1–2 topic chips, member count, live room indicator when active.
4. **Video Room Tile & Control Bar:** High-contrast speaking ring (`2px solid --status-live`), name + muted indicator, host/mod badge, connection quality dots, calm floating dock (`Mic`, `Camera`, `Participants`, `Chat`, `Leave`). Pre-join lobby ALWAYS defaults mic & camera OFF with explicit preview & permission prompts.
5. **States (Mandatory on every data screen):**
   - Skeleton loading shimmer (respects `prefers-reduced-motion`).
   - Empty state with clear explanation + primary action.
   - Error state with retry action and non-technical copy.
   - Offline / reconnecting banner.
6. **Moderation Table & Drawer:** High information density with clear status pills (`Open`, `Under Review`, `Resolved`, `Dismissed`), expandable minimal evidence pane, explicit confirmation dialog for suspension/removal/ban.

---

## 5. Motion Principles

- Functional only: `150ms–220ms cubic-bezier(0.2, 0, 0, 1)` for drawers, tabs, and hover feedback.
- Respect `prefers-reduced-motion` on web and `MediaQuery.disableAnimations` on Flutter.
- No decorative particle effects, bouncing icons, or ambient glows.
