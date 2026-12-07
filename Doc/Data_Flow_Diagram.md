# Data Flow Diagram

This diagram shows how data moves through Syncinary as deployed at <https://syncinary.com>, and where it crosses a trust boundary. It covers the release that includes #155 (paid search routes require a Firebase ID token). Dashed red boxes are trust boundaries; numbers match the flow table below.

Notation: rectangles are external entities, rounded boxes are processes, cylinders are data stores, and arrows are data flows.

```mermaid
flowchart LR
    user["Group member / admin<br/>(browser)"]
    attacker["Anyone on the internet<br/>(scripts, bots, ex-members)"]
    dev["Developers"]

    subgraph TB1 ["TB1 · Untrusted client"]
        app("Flutter web app<br/>Dart, runs in the browser")
    end

    subgraph GCP ["Google Cloud project syncinary-48881"]
        hosting("Firebase Hosting<br/>serves the web build")
        auth("Firebase Authentication<br/>email + Google sign-in")
        subgraph RULES ["Firestore and Storage security rules"]
            fs[("Cloud Firestore<br/>users, groups, members, invites,<br/>inviteCodes, schedule, expenses,<br/>previousRecommendations")]
            storage[("Cloud Storage<br/>group photos")]
        end
        subgraph TB2 ["TB2 · Proxy on Cloud Run (public HTTPS)"]
            guard("Search guard<br/>IP limit → ID token → user limit")
            search("Search routes<br/>/flights* /hotels /airports<br/>/cities /hotel-places /places")
            rec("POST /recommendations<br/>token, limits, filter, Gemini")
            groups("/groups/:id/invitee, /preferences<br/>token, membership, aggregates")
        end
        secrets[("Secret Manager<br/>SERPAPI_KEY, GOOGLE_MAPS_API_KEY,<br/>GEMINI_API_KEY")]
    end

    subgraph TB3 ["TB3 · Paid third-party APIs (billed to team keys)"]
        serp["SerpApi<br/>Google Flights, Hotels, Maps"]
        places["Google Places API"]
        gemini["Gemini API"]
    end
    osm["OpenStreetMap tiles"]

    subgraph TB4 ["TB4 · Public source and CI/CD"]
        repo[("GitHub repo (public)<br/>source + full history")]
        ci("GitHub Actions<br/>tests, scans, deploy on release")
    end

    user -- "1 page load" --> hosting
    hosting -- "2 web build" --> app
    user -- "3 credentials, trip input" --> app
    app -- "4 sign-in" --> auth
    auth -- "5 ID token" --> app
    app -- "6 reads/writes as the signed-in uid" --> fs
    app -- "7 photo upload/download" --> storage
    app -- "8 search query + ID token" --> guard
    guard -- "9 verified uid" --> search
    app -- "10 groupId, schedule + ID token" --> rec
    app -- "11 groupId + ID token" --> groups
    guard -. "verify token" .-> auth
    rec -. "verify token" .-> auth
    groups -. "verify token" .-> auth
    rec -- "12 Admin SDK: group, members, prefs (read); saved plan (write)" --> fs
    groups -- "13 Admin SDK: membership, profiles (read)" --> fs
    secrets -- "14 API keys at startup" --> search
    secrets -- "14" --> rec
    search -- "15 query + SERPAPI_KEY" --> serp
    search -- "16 query + GOOGLE_MAPS_API_KEY" --> places
    rec -- "17 filtered, capped payload + GEMINI_API_KEY" --> gemini
    serp -- "18 results (key stripped)" --> search
    places -- "18" --> search
    gemini -- "19 JSON reply (schema-validated)" --> rec
    app -- "20 tile requests" --> osm
    dev -- "21 commits, PRs" --> repo
    repo -- "22 release triggers deploy" --> ci
    ci -- "23 deploy hosting, proxy image, secret refs" --> GCP
    attacker -. "direct Firestore writes (threat 1)" .-> fs
    attacker -. "scripted searches (threat 2)" .-> guard
    attacker -. "keys in history (threat 2)" .-> repo

    classDef boundary stroke:#d33,stroke-width:2px,stroke-dasharray: 6 4,fill:none
    class TB1,TB2,TB3,TB4,RULES boundary
    style GCP fill:none,stroke:#888
```

## Trust boundaries

| Boundary | What crosses it | What enforces it | Threat |
| --- | --- | --- | --- |
| **TB1 → Firebase rules** (client to Firestore/Storage) | Every read and write from the app (6, 7). The client is untrusted: anyone can call Firestore directly with the public Firebase config. | [`firestore.rules`](../syncinary/firestore.rules), [`storage.rules`](../syncinary/storage.rules): members-only reads, a self-join is pinned to `user`, admin membership needs an admin-issued invite, only admins change members, roles or approved items. The UI also hides admin controls, but that's a convenience, not a control. Tested by 502-4 (emulator) and 501-10. | Threat 1: group takeover through direct Firestore writes (#148) |
| **TB2** (internet to proxy) | Search, recommendation and group-access requests (8, 10, 11) from anyone who can reach the Cloud Run URL. | [`searchGuard.js`](../proxy/searchGuard.js) on every paid search route; `/recommendations` and `/groups` have their own token check and limits. The uid always comes from the verified token, never from the request. Tested by 502-7, 104-3. | Threat 2: theft of paid API quota (#155) |
| **TB3** (proxy to paid APIs) | Billed calls carrying team keys (15–17), and untrusted replies coming back (18, 19). | Keys come only from Secret Manager (14) and are never sent to the client or logged; replies are reduced to allowlisted fields, and Gemini output is schema-validated before use. Tested by 201-5, 104-4, 502-5. | Threat 2 |
| **TB4** (developer to public repo) | Source code and its full history (21), which anyone can read. | gitleaks on every push and PR, secrets only in GitHub Actions and Secret Manager, `.env` gitignored. The SerpApi key leaked in 47e8a41 (#20) has been rotated, so the copy in history is dead. Tested by 502-5. | Threat 2 |

## Data flows

| # | From → To | Data | Protection |
| --- | --- | --- | --- |
| 1–2 | Browser ↔ Firebase Hosting | Web build | HTTPS |
| 3 | User → App | Email/password or Google account, trip details, preferences, expenses | Stays in the browser until 4–11 |
| 4–5 | App ↔ Firebase Auth | Credentials → ID token (1 h, auto-refreshed) | HTTPS; email verification before group access |
| 6 | App → Firestore | Profiles, groups, invites, itinerary, expenses | Security rules (TB1) |
| 7 | App → Storage | Group photos (images ≤ 5 MB) | Storage rules: group admins write, members read |
| 8–9 | App → Proxy search routes | Flight/hotel/place queries + ID token | TB2 guard: 300/min per IP, valid token, 60/min per user |
| 10 | App → `/recommendations` | groupId, current search, schedule items + ID token | Token, 30/min per IP, 10/min per user, 32 KB body cap; server loads preferences itself |
| 11 | App → `/groups` | groupId, invitee email + ID token | Token, membership check, 120/min; returns only uid/username or aggregates |
| 12–13 | Proxy → Firestore (Admin SDK) | Group, member preferences; saved recommendation | Bypasses rules, so membership is checked in code before any member data is read |
| 14 | Secret Manager → Proxy | API keys | Injected as env vars at deploy; never in source or responses |
| 15–17 | Proxy → SerpApi, Google Places, Gemini | Queries; filtered, size-capped group data for Gemini | HTTPS, team keys (TB3) |
| 18–19 | Paid APIs → Proxy | Results; model reply | Allowlisted fields only; Gemini JSON validated against a schema |
| 20 | App → OpenStreetMap | Map tile coordinates | Public, no key |
| 21–23 | Developers → GitHub → Actions → Google Cloud | Code; release builds | Locked `main`, review + green CI to merge; deploy only on a published release |

## Changes since the design document

- Vertex AI became the **Gemini API**, called only from the proxy.
- Kayak deep links became **SerpApi** searches inside the app, plus **Google Places** for airport, city and hotel suggestions.
- The proxy moved from `localhost` to **Cloud Run**, with keys in **Secret Manager**.
- **Firestore and Storage rules** are now in the repo and deployed (threat 1).
- The proxy's search routes now require a **Firebase ID token** and are rate-limited (threat 2, #155).
- New: **Cloud Storage** for group photos, **`/groups`** routes that return aggregates instead of other members' profiles, and saved recommendations in **`previousRecommendations`**.
