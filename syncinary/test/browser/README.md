# Browser verification tests

Run commands from `syncinary/`. These tests require Flutter, Node 22+ and Chrome.
Set `CHROME_EXECUTABLE` if Chrome is not installed at a standard location.
The runner starts a local HTTP server and a separate temporary headless Chrome
profile; it does not use or change your normal browser session.

## N-101-1: page-transition timing

```sh
flutter pub get
flutter build web --release --no-web-resources-cdn --target=test/browser/page_load_app.dart --output=build/page-load
node --test test/browser/page_load.test.mjs
```

The two-second limit comes from NFR-101 in `Doc/Final SDP.md`. The fixture uses
the production theme and page widgets in a **release** build. It covers 16 page
variants: sign-in, sign-up, verification, onboarding, groups, join group, group
detail, personal preferences, expenses, schedule, group preferences, map,
flight form/results and hotel form/results. A 26-transition sequence includes
revisits, repeated three times per dataset (156 measured transitions total).
Every sample must be at most 2,000 ms; averages cannot hide a slow transition.

| Local fixture data | Normal | Large |
| --- | ---: | ---: |
| Groups | 3 | 100 |
| Members per group | 4 | 20 |
| Pending invites | 2 | 30 |
| Schedule days | 3 | 14 |
| Items per day | 2 | 10 |
| Expenses | 5 | 100 |
| Flight/hotel results | 5 each | 50 each |

Chrome's `performance.now()` measures from a synthetic navigation request
through `MaterialPageRoute` until the destination's expected content is in
the visible accessibility tree, the route animation has finished, and no
visible indeterminate progress indicator is exposed in the accessibility tree.
Global Flutter scheduler idleness is not required, since unrelated ongoing
animations must not block a page-transition measurement. Two successive
animation frames then allow a paint. Both timestamps run in the browser,
excluding Node/CDP polling overhead.
Semantics are enabled for observation; their overhead is included. A negative
control delays group data by 2.3 seconds and must fail the same budget check,
proving that a visible heading alone cannot end the measurement.

`build/page-load-report/timings.json` records every sample, dataset sizes,
environment, maximum/median per transition, failures and the negative control.
`timings.md` is the readable report; failures also capture a screenshot. CI
runs this benchmark and uploads the `page-load-timings` artifact even on failure.
Timings depend on runner hardware and load; inspect the report when it fails.

**Scope:** this is an automated rendering baseline, not full end-to-end
NFR-101 evidence. Routes are driven by the fixture, not production buttons.
Data is prepared in memory and delivered asynchronously through service
interfaces; map tiles are local placeholders and the advisor uses its empty
state. External HTTP requests are blocked and fail the test, except CanvasKit's
optional Noto emoji/symbol fallback fonts: those are also blocked, but their
URLs are recorded as exclusions and missing glyphs may render as placeholders.
Firebase/API latency, search submission, network images/fonts, authentication/writes, initial
application download, modal dialogs, other platforms and slow-network behavior
(N-101-2) remain outside this benchmark. Production workflow measurements are
still needed before claiming the entire requirement passes.

## 302-1: onboarding browser refresh

```sh
flutter build web --debug --no-web-resources-cdn --target=test/browser/onboarding_refresh_app.dart --output=build/onboarding-refresh
node --test test/browser/onboarding_refresh.test.mjs
```

This separate fixture uses debug-compatible Firebase fakes. It performs real
document reloads, checks tutorial completion and checks signed-out/unverified
route guards. It shares Chrome/server helpers with the timing test, but its
debug build is never used for performance measurements.
