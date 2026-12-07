# Data Flow Diagram

This diagram shows how data moves through Syncinary as deployed at <https://syncinary.com>, and where it crosses a trust boundary. It covers the release that includes #155 (paid search routes require a Firebase ID token). Dashed red boxes are trust boundaries; numbers match the flow table below.

Notation: rectangles are external entities, rounded boxes are processes, cylinders are data stores, and arrows are data flows.

```mermaid
flowchart TB
    user["Group member / admin<br/>(browser)"]
    attacker["Attacker<br/>(scripts, bots, ex-members)"]
    dev["Developers"]

    subgraph TB1 ["TB1 · Untrusted client"]
        app("Flutter web app<br/>runs in the browser")
    end

    subgraph GCP ["Google Cloud project syncinary-48881"]
        hosting("Firebase Hosting")
        auth("Firebase Authentication<br/>email + Google sign-in")
        subgraph RULES ["Firestore and Storage security rules"]
            fs[("Cloud Firestore<br/>users, groups, invites, inviteCodes,<br/>schedule, expenses, saved plans")]
            storage[("Cloud Storage<br/>group photos")]
        end
        subgraph TB2 ["TB2 · Proxy on Cloud Run (public HTTPS)"]
            search("Search routes + search guard<br/>/flights* /hotels /airports<br/>/cities /hotel-places /places")
            rec("POST /recommendations")
            groups("/groups/:id/…")
        end
        secrets[("Secret Manager<br/>API keys")]
    end

    subgraph TB3 ["TB3 · Paid third-party APIs (billed to team keys)"]
        serp["SerpApi"]
        places["Google Places API"]
        gemini["Gemini API"]
    end
    osm["OpenStreetMap tiles"]

    subgraph TB4 ["TB4 · Public source and CI/CD"]
        repo[("GitHub repo (public)")]
        ci("GitHub Actions")
    end

    hosting -- "1 web build" --> app
    user -- "2 credentials, trip input" --> app
    app <-- "3 sign-in / ID token" --> auth
    app <-- "4 reads and writes as the signed-in uid" --> fs
    app <-- "5 group photos" --> storage
    app <-- "6 search query + ID token / results" --> search
    app <-- "7 groupId, schedule + ID token / plan" --> rec
    app <-- "8 groupId + ID token / aggregates" --> groups
    TB2 -. "9 verify ID token" .-> auth
    rec <-- "10 Admin SDK: group data, saved plan" --> fs
    groups -- "10" --> fs
    secrets -- "11 API keys" --> TB2
    search <-- "12 query + key / results" --> serp
    search <-- "12" --> places
    rec <-- "13 capped payload + key / JSON reply" --> gemini
    app -- "14 tile requests" --> osm
    dev -- "15 commits, PRs" --> repo
    repo -- "16 release" --> ci
    ci -- "16 deploy" --> GCP

    attacker -. "direct Firestore writes (threat 1)" .-> fs
    attacker -. "scripted searches (threat 2)" .-> search
    attacker -. "keys in history (threat 2)" .-> repo

    classDef boundary stroke:#d33,stroke-width:2px,stroke-dasharray: 6 4,fill:none
    class TB1,TB2,TB3,TB4,RULES boundary
    style GCP fill:none,stroke:#888
```

## Trust boundaries

| Boundary | What crosses it | What enforces it | Threat |
| --- | --- | --- | --- |
| **TB1 → Firebase rules** (client to Firestore/Storage) | Every read and write from the app (4, 5). The client is untrusted: anyone can call Firestore directly with the public Firebase config. | [`firestore.rules`](../syncinary/firestore.rules), [`storage.rules`](../syncinary/storage.rules): members-only reads, a self-join is pinned to `user`, admin membership needs an admin-issued invite, only admins change members, roles or approved items. The UI also hides admin controls, but that's a convenience, not a control. Tested by 502-4 (emulator) and 501-10. | Threat 1: group takeover through direct Firestore writes (#148) |
| **TB2** (internet to proxy) | Search, recommendation and group-access requests (6–8) from anyone who can reach the Cloud Run URL. | [`searchGuard.js`](../proxy/searchGuard.js) on every paid search route; `/recommendations` and `/groups` have their own token check and limits. The uid always comes from the verified token, never from the request. Tested by 502-7, 104-3. | Threat 2: theft of paid API quota (#155) |
| **TB3** (proxy to paid APIs) | Billed calls carrying team keys (12, 13), and untrusted replies coming back (12, 13). | Keys come only from Secret Manager (11) and are never sent to the client or logged; replies are reduced to allowlisted fields, and Gemini output is schema-validated before use. Tested by 201-5, 104-4, 502-5. | Threat 2 |
| **TB4** (developer to public repo) | Source code and its full history (15), which anyone can read. | gitleaks on every push and PR, secrets only in GitHub Actions and Secret Manager, `.env` gitignored. The SerpApi key leaked in 47e8a41 (#20) has been rotated, so the copy in history is dead. Tested by 502-5. | Threat 2 |

## Data flows

| # | Between | Data | Protection |
| --- | --- | --- | --- |
| 1 | Firebase Hosting → app | Web build | HTTPS |
| 2 | User → app | Email/password or Google account, trip details, preferences, expenses | Stays in the browser until 3–8 |
| 3 | App ↔ Firebase Auth | Credentials → ID token (1 h, auto-refreshed) | HTTPS; email verification before group access |
| 4 | App ↔ Firestore | Profiles, groups, invites, itinerary, expenses | Security rules (TB1) |
| 5 | App ↔ Storage | Group photos (images up to 5 MB) | Storage rules: admins upload, members read |
| 6 | App ↔ search routes | Flight, hotel and place queries + ID token | TB2 guard: 300/min per IP, valid token, 60/min per user |
| 7 | App ↔ `/recommendations` | groupId, current search, schedule items + ID token | Token, 30/min per IP, 10/min per user, 32 KB body cap; preferences are loaded on the server |
| 8 | App ↔ `/groups` | groupId, invitee email + ID token | Token, membership check, 120/min; returns only uid/username or aggregates |
| 9 | Proxy → Firebase Auth | ID tokens | Verified with the Admin SDK; the uid comes only from the token |
| 10 | Proxy ↔ Firestore (Admin SDK) | Group, member preferences; saved recommendation | Bypasses rules, so membership is checked in code before member data is read |
| 11 | Secret Manager → proxy | SerpApi, Google Maps and Gemini keys | Injected as env vars at deploy; never in source or responses |
| 12 | Proxy ↔ SerpApi, Google Places | Queries + key; results | HTTPS; results reduced to allowlisted fields (TB3) |
| 13 | Proxy ↔ Gemini | Filtered, size-capped group data + key; model reply | Reply validated against a JSON schema |
| 14 | App → OpenStreetMap | Map tile coordinates | Public, no key |
| 15–16 | Developers → GitHub → Actions → Google Cloud | Code; release builds | Locked `main`, review + green CI to merge; deploy only on a published release |

## Changes since the design document

- Vertex AI became the **Gemini API**, called only from the proxy.
- Kayak deep links became **SerpApi** searches inside the app, plus **Google Places** for airport, city and hotel suggestions.
- The proxy moved from `localhost` to **Cloud Run**, with keys in **Secret Manager**.
- **Firestore and Storage rules** are now in the repo and deployed (threat 1).
- The proxy's search routes now require a **Firebase ID token** and are rate-limited (threat 2, #155).
- New: **Cloud Storage** for group photos, **`/groups`** routes that return aggregates instead of other members' profiles, and saved recommendations in **`previousRecommendations`**.
