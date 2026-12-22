# Hearth — Moderation Playbook

**Version:** 1.0.0  
**Audience:** Community Hosts/Moderators (`owner`/`moderator`), Platform Moderators (`platform_moderator`), Platform Administrators (`platform_admin`)  
**Console:** `/admin` (Platform RBAC enforced server-side)  
**Primary Endpoints:** `POST /functions/v1/room-control`, `POST /functions/v1/moderation-action`

---

## 1. Moderation Principles

1. **Safety first, proportionality second:** Stop ongoing harm immediately (mute/remove/lock/end room), then determine proportional long-term action based on evidence and history.
2. **Every action is audited:** No silent kicks or unrecorded suspensions. All room-control enforcement and platform moderation actions write an immutable entry in `public.moderation_actions` with a clear `reason`.
3. **Minimum necessary access:** Moderators inspect only the account metadata and report evidence required to resolve the case — never browse unrelated private data.
4. **Role hierarchy integrity:** Community moderators govern their own community only. Only `platform_admin` can suspend another moderator/admin, issue indefinite suspensions, or archive/takedown a community.
5. **Human-readable transparency:** Affected members receive a neutral, respectful `moderation_notice` explaining the outcome and how to review guidelines or appeal.

---

## 2. Severity Levels & Triage SLAs

| Severity | Examples | First Response SLA | Resolution Target | Immediate Action |
| :--- | :--- | :--- | :--- | :--- |
| **SEV-1 — Critical** | CSAM/CSAE, credible imminent violence/self-harm threat, severe doxxing, active coordinated raid in a live room | **< 15 min** | **< 1 hour** | End room or lock immediately; eject & suspend user(s); escalate to `platform_admin` for legal/safety escalation. |
| **SEV-2 — High** | Harassment, hate speech, non-consensual explicit content, impersonation, ban evasion, repeated unwanted contact across blocks | **< 1 hour** | **< 4 hours** | Remove from live room / soft-delete offending message; temporary suspension (24h–168h) or community ban. |
| **SEV-3 — Medium** | Persistent disruption/spam, off-topic flooding, minor guideline violations after warning, misleading community info | **< 4 hours** | **< 24 hours** | Mute in room or delete message; issue warning / moderation notice; resolve or dismiss with clear note. |
| **SEV-4 — Low** | Duplicate reports, misunderstandings, interpersonal disagreements without guideline violation | **< 24 hours** | **< 72 hours** | Document context and `dismiss_report` with objective rationale; remind parties of block controls. |

---

## 3. Report Resolution Workflow

```mermaid
flowchart LR
    Open["Report Created (open)\nvia submit_report()"] --> Assign["Assign Moderator\naction: assign_report\nstatus: under_review"]
    Assign --> Review["Inspect Evidence\n(Minimal target metadata,\nprior moderation_actions,\nreported message/room)"]
    Review --> Action{"Guideline\nViolation?"}
    Action -- "No" --> Dismiss["action: dismiss_report\nDocument rationale"]
    Action -- "Yes" --> Enforce["Enforce Proportional Action\n(delete_message, ban_from_community,\nsuspend_user, archive_community)"]
    Enforce --> Resolve["action: resolve_report\nRecord resolution_note &\nnotify affected user"]
```

### Step-by-Step Checklist
1. **Claim the report** using `assign_report` (`reportId`, optional `targetUserId` defaulting to caller) so two moderators do not act inconsistently on the same case. Status moves to `under_review`.
2. **Review minimal evidence:**
   - Reported target (`user`, `community`, `room`, or `message`).
   - Prior `moderation_actions` involving the target user or community (check for escalation pattern).
   - Verify reporter is not abusing the report button (avoid retaliating against reporters).
3. **Execute enforcement action** (all require `reason` of 5–1000 characters):
   - Disruptive chat message → `delete_message` (`targetMessageId`).
   - Community-specific misconduct → `ban_from_community` (`targetUserId`, `targetCommunityId`) — also removes user from active rooms in that community.
   - Platform-wide or severe misconduct → `suspend_user` (`targetUserId`, `durationHours` 1–8760). Automatically ejects the user from all active LiveKit rooms and sends a `moderation_notice`.
   - Unsafe/malicious community → escalate to `platform_admin` for `archive_community` (`targetCommunityId`), which also closes all active/scheduled rooms in that community.
4. **Close the report** via `resolve_report` (or `dismiss_report` if no violation) with a concise, factual `resolution_note` free of unnecessary PII.

---

## 4. Escalation & Suspension Policy

| Offense Pattern | Recommended Action | Duration | Who Can Issue |
| :--- | :--- | :--- | :--- |
| First minor disruption (SEV-3) | Mute / delete message + warning notice | None | Host / Community Mod / Platform Mod |
| Repeated minor disruption (2nd) | Community removal or short cooldown suspension | 24 hours | Platform Mod / Admin |
| Moderate harassment / spam (SEV-2) | Temporary platform suspension | 72–168 hours (3–7 days) | Platform Mod / Admin |
| Severe harassment / ban evasion | Extended platform suspension | 336–720 hours (14–30 days) | Platform Mod / Admin |
| Critical safety violation (SEV-1) | Indefinite suspension pending admin review/legal | Indefinite (`durationHours` omitted) | **`platform_admin` only** |
| Action targeting `platform_moderator` or `platform_admin` | Escalate to senior admin review | As determined | **`platform_admin` only** (`ROLE_HIERARCHY_DENIED` otherwise) |

### Appeal Policy
1. Users suspended temporarily or indefinitely see the suspension gate with the end timestamp (if timed) and appeal instructions.
2. **Appeals must be reviewed by a different moderator/admin** than the actor who issued the original action whenever possible.
3. Review criteria:
   - Did the evidence clearly support a guideline violation?
   - Was the sanction proportional to severity and prior history?
   - Is there new context (e.g., compromised account or mistaken identity)?
4. If an appeal is upheld, execute `unsuspend_user` or `unban_from_community` with a reason referencing the appeal outcome. An automatic `moderation_notice` informs the member that access is restored.
5. Note: A `platform_moderator` cannot unsuspend another moderator/admin or overturn an indefinite suspension issued by a `platform_admin` without admin authorization.

---

## 5. Live-Room Disruption Protocol

When disruption occurs inside an active LiveKit video room, act in escalating order to protect participants swiftly:

1. **Assess & De-escalate (if low severity):** Remind speaker of room guidelines verbally or via room chat.
2. **Mute immediately (`room-control` → `mute_participant`):**
   - Calls LiveKit `MutePublishedTrack` on active audio tracks.
   - Persists `room_participants.is_muted_by_mod = true`, so even if the user reconnects or requests a fresh token, `canPublish` remains `false` until cleared by a host/moderator.
3. **Remove disruptive participant (`room-control` → `remove_participant`):**
   - Calls LiveKit `RemoveParticipant` to terminate WebRTC media immediately.
   - Marks `room_participants.status = 'removed'` and `left_at = now()`.
   - Logs immutable `moderation_actions` entry.
4. **Lock room during coordinated raid (`room-control` → `lock_room`):**
   - Prevents any new non-moderator joins (`403 ROOM_LOCKED` from `livekit-token`).
   - Current legitimate members can finish safely while moderators remove bad actors.
5. **End room immediately (`room-control` → `end_room`):**
   - Marks room `ended`, disconnects all participants via LiveKit `DeleteRoom`, prevents future token issuance (`409 ROOM_ENDED`).
6. **Follow up:** Ban repeat offenders from the community (`ban_from_community`) or suspend at platform level (`suspend_user`), and file/resolve the linked report.

> **Honest failure handling:** If LiveKit credentials are temporarily unavailable (`503 LIVEKIT_UNCONFIGURED` or `502 LIVEKIT_ERROR`), do **not** assume a participant was ejected from media. Immediately escalate to operations and use `end_room` / `lock_room` / `suspend_user` to block new token issuance while restoring media service.

---

## 6. Moderator Privacy & Confidentiality Rules

1. **Never disclose reporter identity:** Reporters' identities must never be shared with the reported user or posted in public/community channels.
2. **Never expose blocker direction:** Room warnings (`blockedParticipantWarnings`) indicate only that a blocked relationship exists, never who initiated the block. Respect this confidentiality in communication.
3. **No PII in `reason` or `resolution_note`:** Write objective, factual notes (e.g., *"Repeated unsolicited harassment after warning in room; 72h suspension applied"*) — never paste emails, phone numbers, raw tokens, addresses, or verbatim slurs unless strictly required inside the secure evidence reference.
4. **No out-of-band screenshots or leaks:** Do not copy report details, user avatars, or private evidence to personal devices, unapproved chat tools, or social media.
5. **No self-moderation or conflicts of interest:** Edge Functions enforce `ROLE_HIERARCHY_DENIED` on self-targeted suspensions/removals. Recuse yourself from reports involving friends, personal disputes, or your own communities when acting as a `platform_moderator` — reassign to a peer moderator via `assign_report`.
6. **Audit accountability:** All moderator reads and actions are scoped to authorized accounts and actions are permanently logged in `moderation_actions`. Misuse of moderation privileges is itself a SEV-1/SEV-2 violation subject to immediate role revocation by `platform_admin`.

---

## 7. Quick Reference — Reason Writing Guide

Good reason examples (clear, objective, privacy-safe):
- `"Repeatedly interrupted speakers after warning; muted audio track per room guidelines."`
- `"Confirmed spam links posted in community chat across 4 messages; message deleted and 24h suspension issued."`
- `"No guideline violation found; interpersonal disagreement resolved by advising block controls."`
- `"Appeal upheld after verifying account takeover context; suspension lifted."`

Avoid:
- Vague text (`"bad"`, `"kicked"`, `"spam"`).
- Speculative accusations or emotional language.
- Emails, phone numbers, IP addresses, or reporter names.
