# How Omegle Was Made vs. Hearth's Final Architecture

This document answers a key product and engineering question: **what made Omegle work so well technically and experientially, why did it shut down, and how does Hearth adopt the best of it safely?**

---

## 1. How Omegle Actually Worked Under the Hood

1. **Tag-Based Matchmaking Queue (Lightweight Backend)**
   - Users typed 1–5 short interest tags (e.g., `music`, `film`, `coding`).
   - An in-memory queue paired two waiting sockets sharing at least one tag (falling back to general queue when idle).
2. **Real-Time Signaling Channel**
   - Originally long-polling HTTP (`events`), later WebSockets — exchanging tiny JSON messages: `waiting`, `connected`, `gotMessage`, `typing`, `iceCandidate`, `offer`, `answer`, `strangerDisconnected`.
3. **Media Transport (Peer-to-Peer WebRTC)**
   - Early Omegle used Flash RTMP; modern Omegle used **WebRTC** (peer-to-peer `RTCPeerConnection` with STUN/TURN relays for NAT traversal).
   - Video/audio flowed directly between two browsers once signaling completed, keeping Omegle's server bandwidth bill tiny.
4. **Split-Screen UX That Made It Iconic**
   - Zero-clutter layout: live video on the left/main stage, instant scrolling text chat on the right, single prominent **"Next / Stop"** control, and immediate visual feedback when reconnecting.

---

## 2. Why Pure Omegle Failed in Production

| Weakness of Classic Omegle | Real-World Consequence |
| :--- | :--- |
| **Unrestricted anonymous stranger roulette** | Severe abuse, harassment, non-consensual exposure, and legal liability — ultimately led to Omegle shutting down in November 2023. |
| **Peer-to-peer IP exposure** | Direct P2P WebRTC leaks participants' IP addresses to strangers unless forced through TURN relays (negating P2P cost savings). |
| **No authentication or persistent identity** | Ban evasion took 1 second (refresh tab / clear cookie). |
| **No server-side media moderation** | Operators could not cleanly mute or remove disruptive streams in real time. |
| **Poor group & mobile battery scaling** | P2P mesh breaks down beyond 3–4 people and drains mobile batteries on uploads. |

---

## 3. Hearth's Final Choice: "Best of Omegle" + Safe SFU Architecture

Hearth keeps **every great UX & speed insight** from Omegle while replacing every unsafe or brittle layer with modern production engineering:

| Layer | Classic Omegle | Hearth (Final Architecture) | Why Hearth Wins |
| :--- | :--- | :--- | :--- |
| **Discovery / Matchmaking** | Random anonymous queue | **Safe Interest-Matched Live Lounge** (`/lounge` + `find_matching_rooms()` RPC) | Scores unlocked, non-full live community rooms by shared topics + language + activity. Zero random anonymous exposure. |
| **Media Engine** | P2P WebRTC (leaks IP, poor group scale) | **LiveKit SFU (WebRTC)** with 15-min server-signed JWT | Hides user IPs from other participants, scales to 12–50-person rooms, adaptive simulcast, TURN built in, server-side mute/kick. |
| **Pre-Join Safety** | Instant camera exposure | **Lobby Preview (mic & cam OFF by default)** | Explicit OS/browser permissions, guidelines check, and blocked-member consent warning before connecting. |
| **In-Room UX** | Split video + side chat + Next button | **Split video + real-time `room_id` chat + one-tap "Next Room"** | Keeps Omegle's effortless video+chat rhythm and fast room rotation, while every message is moderated, rate-limited, reportable, and block-filtered. |
| **Connections** | Lost forever when tab closes | **Consent-based Invitations & Connections** | Send an explicit connection request from inside a room roster or community hub — mutual acceptance unlocks persistent connections. |
| **Trust & Safety** | Minimal / reactive | **Auth + RLS (20/20 tables) + Immutable Audit Log + `/admin` Console** | Account suspensions, bans, and moderator removals persist across devices and sessions. |

---

## 4. What Powers the New Live Lounge Flow

```mermaid
flowchart LR
    U["Authenticated Member"] --> L["Live Lounge (/lounge)\nPick 1–3 topics + language"]
    L --> RPC["PostgreSQL RPC:\nfind_matching_rooms()"]
    RPC -->|"Ranked, unlocked, non-blocked,\nnon-banned, open-capacity rooms"| Card["Best Match Card +\n'Join Best Match'"]
    Card --> Lobby["Pre-Join Lobby (/rooms/:id)\nMic OFF · Cam OFF · Guidelines"]
    Lobby --> Token["Server Token Endpoint\n(Membership + Block + Rate Limit)"]
    Token --> LK["LiveKit SFU Room\nSplit Video + Realtime Chat"]
    LK -->|"One-tap 'Next Room'"| Next["Graceful Disconnect →\nNext Best Match Lobby"]
```

This delivers the **speed, warmth, and serendipity** people loved about Omegle — completely re-engineered for safety, privacy, mobile performance, and sustainable community growth.
