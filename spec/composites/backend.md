# Zephyr backend

The service that owns planning and training data for every client. The Mac, the iPhone and [Zephyr for web](web-app.md) become frontends: they ask it for the plan, the day and progress, send it what happened (rides, check-ins, edits) and cache what it answers. It grows out of today's Worker at zephyr.houwert.dev and replaces "plan on the device, sync records through the Worker".

**Level:** composite<br>
**Leads:** both (the Apple apps' current behaviour is the reference the port must match)<br>
**Uses:** [Week planner](../engine/week-planner.md), [Replanning](../engine/replanning.md), [Readiness](../engine/readiness.md), [Training load](../engine/training-load.md), [Workout library](../engine/workout-library.md), [Account sign-in](account-sign-in.md), [Connections screen](connections-screen.md)<br>
**Used by:** [Zephyr for web](web-app.md), [App shell](app-shell.md), [Today screen](today-screen.md), [Plan screen](plan-screen.md), [Progress screen](progress-screen.md)

### The decision

Decided by Douwe on 2026-12-29: Zephyr moves to a backend plus frontends model. One backend plans for all three clients and holds the training data; it is a new TypeScript service on Cloudflare, with no Swift on the server (no ZephyrKit in WebAssembly, no Swift server host). (confirmed by @DouweBos (owner), 2026-12-29 backend decision)

This reverses today's guidance, and the implementation must change it in the commit that starts the work (this spec-only commit doesn't):

- CLAUDE.md, Development Guidelines: "Plans are generated on-device in ZephyrKit and synced through the Worker; the Worker only holds secrets (OAuth exchanges, provider tokens) and webhooks." It becomes: plans, metrics and readiness are computed by the backend's TypeScript engine; the apps cache them and ride with them.
- CLAUDE.md's ZephyrKit section and repository layout (ZephyrKit keeps only what a ride needs live, plus the API client and caches), and `worker/README.md`'s opening ("Zephyr generates plans on-device, so this backend only…").
- Every engine spec that moves: its Implementations name the TypeScript code and its rule proofs move to TypeScript tests. Each engine spec now says where it runs.

## Anatomy

Status: confirmed by @DouweBos (owner), 2026-12-29 backend decision

### Responsibilities

1. **Auth.** Verifies Clerk session tokens from the apps and the web origin, as the Worker does today; one account, any client.
2. **Training data, authoritative.** The rider's profile and settings, the plan (with its revision and engine version), activities and their summaries, FIT files (R2), strength logs, custom workouts, morning check-ins, Health daily summaries from the iPhone, nudges, and progression (XP, level, achievements, garage unlocks).
3. **The engine, in TypeScript.** Onboarding's first plan, the rolling week planner, every replan (tired, readiness advice, make it longer, another workout like this, moves, weather swaps, custom swaps, shape your training, breaks, replan from rides), metrics (TSS, CTL/ATL/TSB, eFTP, power curve, rider profile, FTP prediction, training summary, time in zones, bests), readiness, zones, the workout library and notation, fitness tests and their results, and the plan's Zephyr Ride event offers.
4. **Catalog.** `catalog.json` served public, as today, plus each workout's steps already expanded from its notation, so no client parses notation.
5. **Connections and webhooks.** Provider OAuth, tokens, imports, webhooks, workout sends and the intervals.icu calendar, as today; a new ride from a webhook now replans server-side.
6. **Weather for swaps.** The backend fetches the forecast for the rider's training area and runs swap advice itself, so every client sees the same swap cards. (proposed)
7. **Push.** APNs for the companion and a plan-changed nudge, as today.

### What moves to TypeScript and what stays in Swift

Moves to the backend, and is deleted from ZephyrKit after cut-over (about 8,600 lines of Swift today):

- `Planning/`: week planner, periodization, replanner, plan edits, breaks, nudges, readiness advice, custom swaps, workout suggester, training bias and status.
- `Metrics/`: training load, fitness model and forecast, power curve, critical power and eFTP, FTP prediction and its log, rider profile, readiness, Health baselines, RPE calibration, training summary.
- `Library/`: catalog, notation, lengths, breakdowns, custom workouts, the import readers for .zwo, .erg/.mrc and .fit workouts, the strength library.
- `Progress/`: XP, levels, achievements, plan streak, garage unlocks.
- `Weather/` swap advice, `Events/` schedule and plan offers, fitness test results, and the sync engine (replaced by the API client).

Stays in Swift on the Mac and iPhone, because a ride needs it live and offline: ride simulation and physics, group rides, races and race watch, pace partners, routes and route import, the world, trainer control (FTMS, ERG, SIM, virtual shifting), sensors and power match, the smart fan, the workout player (it plays steps the backend expanded), FIT recording and encoding, live ride numbers (NP, IF, TSS and zone colour while riding), ride progress during a ride, audio, the Edge remote, the companion link, HealthKit reading and the daily summary it reduces to, the EventKit calendar, the Zwift folder, multi-rider sign-in on one Mac, and the assistant's link into the app.

### API surface

The API evolves `ZephyrAPI` into a versioned `/v2`; `/v1/sync` retires at cut-over. Request and response types live in one shared TypeScript package that the backend and the web import; the Swift client mirrors them, checked by contract tests on recorded JSON. (proposed)

| Area | Endpoints (proposed) |
| ---- | -------------------- |
| Public | `GET /v2/config`, `GET /v2/catalog` (with expanded steps), `GET /v2/sample-plans` |
| Account | `GET /v2/me`, `GET /v2/profile`, `PATCH /v2/profile` (field-level), `POST /v2/onboarding` (builds the first plan) |
| Plan | `GET /v2/plan?from=&to=` (sessions, revision, engine version; ETag), `POST /v2/plan/ops` (one intent with a client op id: move, swap, undo swap, another like this, ease, make longer, move for readiness, skip, break, shape, replan from rides, swap for a custom workout), answering the new plan, what changed, and any refusal with the planner's reason |
| Day | `GET /v2/today` (readiness, today's sessions, advice, weather swaps, block, week, form, level, coming up, recent), `POST /v2/checkins` |
| Progress | `GET /v2/progress?range=` (fitness series, power curve, rider profile, eFTP and prediction, weekly load, totals, zones, bests), `GET /v2/achievements` |
| Activities | `GET /v2/activities`, `GET /v2/activities/:id`, `PUT /v2/fit/:id` (a ride recorded on a device; the backend decodes it and computes its summary and compliance), `PUT /v2/strength/:id`, `DELETE /v2/activities/:id` |
| Workouts | `GET/PUT/DELETE /v2/workouts/:id` (custom), `POST /v2/workouts/import` (a file, parsed server-side), `POST /v2/workouts/preview` (load, IF and profile of a draft in the builder) |
| Health | `PUT /v2/health/days` (the iPhone's daily summaries only) |
| Changes | `GET /v2/changes?since=` (a cursor over what changed, so a device refreshes only its stale caches) |
| Unchanged | `/v1/routes`, providers, OAuth callbacks, webhooks, push |

### Backend shape on Cloudflare

- **One API Worker** (today's `zephyr` Worker, grown): routing, auth, rate limits, and the engine as a library it calls in-process. (proposed)
- **D1** stays the store, with a fresh schema for the new model: profile, plan sessions, plan revisions, activities, check-ins, Health days, custom workouts, progression. **R2** keeps FIT files and route islands; **KV** keeps OAuth state, provider tokens (still encrypted with `TOKEN_ENCRYPTION_KEY`) and rate limits.
- **A Durable Object per rider** serializes everything that writes the plan (ops from any client, webhooks, the morning roll), so two clients never replan from the same revision at once. (proposed)
- **Queues** carry slow work off the request: a webhook's new ride is fetched, decoded, summarised and replanned in a consumer; a FIT upload answers at once and replans behind it; provider backfills. (proposed)
- **A Cron Trigger** rolls each rider's plan forward and refreshes weather swaps each morning in the rider's time zone. (proposed)
- **The web frontend** is its own Worker with static assets on its own origin (see [Zephyr for web](web-app.md)); the API allows that origin over CORS.

### Repository layout (proposed)

```
backend/             # the API Worker (today's worker/, renamed): routes, D1 migrations, queues, the rider Durable Object
engine/              # the TypeScript training engine: pure functions, no Cloudflare or DOM dependencies, vitest; catalog.json
api/                 # shared request and response types for backend/ and web/
web/                 # Zephyr for web
Packages/ZephyrKit/  # Swift: what the ride needs live, plus the API client and caches
```

An npm workspace at the root ties `backend/`, `engine/`, `api/` and `web/` together; `worker/catalog/catalog.json` moves to `engine/catalog/`.

## States

Status: confirmed by @DouweBos (owner), 2026-12-29 backend decision

### Data ownership

| Data | Authoritative | On devices |
| ---- | ------------- | ---------- |
| Plan, revisions, nudges, swaps | Backend | Cached: from yesterday to four weeks out, with expanded steps and zones for every ride, so rides work offline |
| Profile and settings | Backend (field-level last write wins) | Cached; device-only settings (appearance, ride and trainer defaults, sensors, the Zwift folder, calendar on or off) stay local |
| Activities and FIT | Backend once uploaded | A recorded ride stays on the device until the backend accepts its FIT |
| Check-ins, strength logs | Backend once uploaded | Queued until accepted |
| Metrics, readiness, progress, achievements | Backend (computed) | The last answer, shown with its age |
| Health | Raw readings never leave the iPhone; the backend holds only daily summaries (HRV, resting HR, sleep, as synced today) and computes baselines from them | The iPhone reads HealthKit and reduces each day to its summary |
| Weather | Backend, for the rider's training area (proposed) | Not needed for swaps |
| Routes and islands | R2, as today | As today |
| Claude accounts (assistant) | Never on the backend | Mac only |

Privacy: everything above sits in D1, R2 and KV, which Cloudflare encrypts at rest; provider tokens are encrypted again by the Worker. Douwe has said encryption at rest is good enough, so training data is not end-to-end encrypted. (confirmed by @DouweBos (owner), 2026-12-29)

### A client's connection

| State | Apple apps | Web |
| ----- | ---------- | --- |
| Online | Reads from the backend; refreshes caches on launch, on coming to the foreground and from the changes cursor; edits go up at once | Same, without a persistent cache |
| Offline | The cached plan, Today and session details; rides and strength sessions record and queue; check-ins queue; planner actions (move, ease, swap, shape, another like this, make longer, replan) are disabled with "Needs a connection"; Progress shows the cached numbers with "Updated 2 h ago"; How it went reads "Waiting to sync" (proposed) | A full-page offline state; nothing edits (see [Zephyr for web](web-app.md)) |
| Back online | Queued uploads go first, in order; the backend replans from them; the cached plan refreshes and a toast says what changed | Reloads the screen |
| Backend error | The cached data with a danger line "Couldn't reach Zephyr" and Try again | The screen's error state |
| Op refused | The plan stays; a toast gives the planner's reason, as today | Same |

## Rules

Status: confirmed by @DouweBos (owner), 2026-12-29 backend decision

- [Mac] [iPhone] [Web] Given any client, when it shows the plan, then the plan comes from the backend and every client shows the same revision once refreshed. no coverage: not built yet
- [Mac] [iPhone] Given the rider is offline, when they ride a planned session, then it plays its cached expanded steps in ERG and the ride uploads when the connection returns. no coverage: not built yet
- [Mac] [iPhone] Given the rider is offline, when they try a planner action, then it is disabled and says it needs a connection, and the cached plan doesn't change. no coverage: not built yet (proposed)
- [Mac] [iPhone] Given queued rides and check-ins, when the connection returns, then they upload in the order they happened and the plan refreshes once after the replan. no coverage: not built yet
- [Mac] [iPhone] [Web] Given two clients send an op against the same revision, when the backend applies them, then it applies them one after the other against the latest plan and answers each with the plan it produced or the planner's refusal. no coverage: not built yet
- [iPhone] Given Health in readiness is on, when the iPhone syncs, then only the daily summaries go up, never raw samples. no coverage: not built yet

### Consistency

- The engine is pure: the same inputs (profile, history, check-ins, Health summaries, forecast, nudges, today's date and the rider's time zone) and the same engine version give the same plan. It reads no clock and no global random source; variety comes from a generator seeded by the plan and the date.
- Every plan revision records the engine version that produced it, so a bug report can name it.
- There is no on-device planner, so no second implementation to drift from. The only Swift arithmetic left that overlaps the engine is the live ride's NP, IF and TSS, kept in step with the engine by shared fixtures.

### No drift during the port

- The engine specs (`spec/engine/`) are the contract for the TypeScript engine. Each `[Engine]` rule's proof moves from its ZephyrKit test to a TypeScript test as that rule is ported; `check-specs` already finds a test file by name, so `planner.test.ts#…` proofs work unchanged.
- Parity: a ZephyrKit test target writes today's outputs (plans, replans, metrics, readiness, expanded steps) for shared fixture riders to JSON; the engine's parity tests read the same fixtures and must match, within stated floating-point tolerances. Parity runs in CI until cut-over.
- At cut-over the Swift engine code, its tests and the parity writer are deleted in the same change; nothing is kept alongside.

## Interactions

Status: proposed

Not applicable: the backend has no UI. What riders see of it is in the States tables and in each screen's spec.

## Platform notes

Status: confirmed by @DouweBos (owner), 2026-12-29 backend decision

- **Mac and iPhone:** become frontends that ask and cache. The training store keeps its shape for the views but fills from the API instead of generating, and its writes become ops or uploads. Riding is unchanged and stays fully offline.
- **Mac:** the assistant's tools that change the plan go through the backend's ops like any other edit; Claude accounts stay on the Mac.
- **Web:** has no cache or queue; it needs the backend for everything.

### Migration

Not a production app, so there is no data migration (CLAUDE.md): at cut-over the backend starts with a fresh schema, riders sign in and onboard again, and their history comes back through the providers' existing backfill (Strava, intervals.icu, Garmin). Rides recorded only in Zephyr are lost; this is accepted. (proposed)

### Order of work (proposed)

1. **Decide and document.** Confirm this spec and [Zephyr for web](web-app.md); update CLAUDE.md, the Worker README and the engine specs' wording.
2. **Skeleton.** The workspace layout, `api/` types, `/v2` routes answering fixtures, the rider Durable Object, the fresh D1 schema, Clerk for the web origin, CI for `engine/` and `backend/`.
3. **Port the engine with parity.** Library and notation first (smallest, and everything depends on it), then training load and metrics, zones and FTP, readiness, periodization and the week planner, replanning, nudges, progression, weather swaps. Each engine spec's proofs move as its rules pass parity.
4. **Serve it.** Plan, Today, Progress, ops, uploads and webhook replans on the backend, behind the parity suite.
5. **Switch the Apple apps.** The API client and caches in ZephyrKit, the offline queue, the "Needs a connection" states; then delete the Swift engine, `/v1/sync` and the parity writer in one change.
6. **Zephyr for web.** Read-only screens first (sign-in, Today, Plan, Progress, Library), then editing, onboarding, connections and settings.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Missing | Plans on-device in ZephyrKit and syncs records through the Worker today |
| iPhone | Missing | Plans on-device in ZephyrKit and syncs records through the Worker today |
| Web | Missing | Not built |

## Open questions

- Offline planner actions on the Apple apps: disable them with "Needs a connection" (recommended: honest, nothing to rebase), or queue them as intents replayed on reconnect with a "Waiting to sync" mark on the session. Owner: Douwe.
- The rider's training area for weather: a coarse location (rounded to about 10 km) that the apps set from the device and the web asks for once (recommended), or devices push their forecast to the backend. And the source: Open-Meteo server-side (recommended: free, no key) or WeatherKit's REST API with an Apple key as a secret. Owner: Douwe.
- Storage per rider: D1 for everything with the Durable Object only as a write lock (recommended: one schema, easy queries and backups), or each rider's data in its Durable Object's own SQLite. Owner: Douwe.
- Repository layout: `backend/` (renamed from `worker/`), `engine/`, `api/` and `web/` in one npm workspace (recommended), or `worker/` growing with the engine inside it. Owner: Douwe.
- One API Worker with the engine in-process (recommended: a replan is milliseconds of CPU, well inside a Worker's limits) or a separate engine Worker behind a service binding. Owner: Douwe.
- Cut-over: one release that switches the Apple apps and drops `/v1/sync`, with riders re-onboarding and backfilling from providers (recommended), or keep `/v1/sync` alive for one release. Owner: Douwe.
- A finished ride's numbers: the backend recomputes them from the FIT and the device's figures are discarded (recommended: one source of truth), or the device's figures are kept. Owner: Douwe.

## Implementations

- Backend: `worker/src/router.ts`, `worker/src/sync.ts` (today's Worker, which this replaces; the engine and `/v2` aren't built)
- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/SyncEngine.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Sync.swift`
- iPhone: `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/SyncEngine.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Sync.swift`
