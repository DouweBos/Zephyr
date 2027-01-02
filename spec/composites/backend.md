# Zephyr backend

The service that owns planning and training data for every client. The Mac, the iPhone and [Zephyr for web](web-app.md) become frontends: they ask it for the plan, the day and progress, send it what happened (rides, check-ins, edits) and cache what it answers. It grows out of today's Worker at zephyr.houwert.dev and replaces "plan on the device, sync records through the Worker".

**Level:** composite<br>
**Leads:** both (the Apple apps' current behaviour is the reference the port must match)<br>
**Uses:** [Week planner](../engine/week-planner.md), [Replanning](../engine/replanning.md), [Readiness](../engine/readiness.md), [Training load](../engine/training-load.md), [Workout library](../engine/workout-library.md), [Account sign-in](account-sign-in.md), [Connections screen](connections-screen.md)<br>
**Used by:** [World tiles](world-tiles.md), [Zephyr for web](web-app.md), [App shell](app-shell.md), [Today screen](today-screen.md), [Plan screen](plan-screen.md), [Progress screen](progress-screen.md)

### The decision

Decided by the maintainer on 2026-12-29: Zephyr moves to a backend plus frontends model. One backend plans for all three clients and holds the training data; it is a new TypeScript service on Cloudflare, with no Swift on the server (no ZephyrKit in WebAssembly, no Swift server host). (confirmed by the maintainer, 2026-12-29 backend decision)

CLAUDE.md and `backend/README.md` say so: plans, metrics and readiness are computed by the backend's TypeScript engine; the apps cache them and ride with them. Each engine spec says where it runs; as a rule is ported, its Implementations name the TypeScript code and its proof moves to a TypeScript test.

Zephyr has never been live and has no users, so nothing is migrated, versioned or kept for compatibility: the new model replaces the old outright. (confirmed by the maintainer, 2026-12-29)

## Anatomy

Status: confirmed by the maintainer, 2026-12-29 backend decision

### Responsibilities

1. **Auth.** Verifies Clerk session tokens from the apps and the web origin, as the Worker does today; one account, any client.
2. **Training data, authoritative.** The rider's profile and settings, the plan (with its revision and engine version), activities and their summaries, FIT files (R2), strength logs, custom workouts, morning check-ins, Health daily summaries from the iPhone, nudges, and progression (XP, level, achievements, garage unlocks).
3. **The engine, in TypeScript.** Onboarding's first plan, the rolling week planner, every replan (tired, readiness advice, make it longer, another workout like this, moves, weather swaps, custom swaps, shape your training, breaks, replan from rides), metrics (TSS, CTL/ATL/TSB, eFTP, power curve, rider profile, FTP prediction, training summary, time in zones, bests), readiness, zones, the workout library and notation, fitness tests and their results, and the plan's Zephyr Ride event offers.
4. **Catalog.** `catalog.json` served public, as today, with every workout at every length already expanded: each variant's steps (zoned, by-feel reps flagged), length, TSS, IF, time in zones, folded blocks and main efforts, and the zones' RPE and heart-rate table. Custom workouts and the builder's previews come expanded the same way. No client parses notation or scores a workout; the ride engine is handed the served steps from the cached catalog, so rides work offline. (observed)
5. **Connections and webhooks.** Provider OAuth, tokens, imports, webhooks, workout sends and the intervals.icu calendar, as today; a new ride from a webhook now replans server-side.
6. **Weather for swaps.** The backend fetches the forecast from Open-Meteo for the rider's training area, a coarse location rounded to about 10 km that the apps set from the device and the web asks for once, and runs swap advice itself, so every client sees the same swap cards. (confirmed by the maintainer, 2026-12-29)
7. **Push.** APNs for the companion and a plan-changed nudge, as today.

### What moves to TypeScript and what stays in Swift

Moves to the backend, and is deleted from ZephyrKit when the Apple apps switch to the API (about 8,600 lines of Swift today):

- `Planning/`: week planner, periodization, replanner, plan edits, breaks, nudges, readiness advice, custom swaps, workout suggester, training bias and status.
- `Metrics/`: training load, fitness model and forecast, power curve, critical power and eFTP, FTP prediction and its log, rider profile, readiness, Health baselines, RPE calibration, training summary.
- `Library/`: catalog, notation, lengths, breakdowns, custom workouts, the import readers for .zwo, .erg/.mrc and .fit workouts, the strength library.
- `Progress/`: XP, levels, achievements, plan streak, garage unlocks, and the progress a ride says as it goes, read off a snapshot the server sends (done 2026-12-31: ZephyrKit keeps only the answer's types; confirmed by the maintainer, 2026-12-31).
- `Weather/` swap advice, `Events/` schedule and plan offers (done 2026-12-30: the apps read the backend's calendar and ZephyrKit's `Events/` is deleted), fitness test results, and the sync engine (replaced by the API client).

Stays in Swift on the Mac and iPhone, because a ride needs it live and offline: ride simulation and physics, group rides, races and race watch, the world's riders and pacers, routes and route import, the world, trainer control (FTMS, ERG, SIM, virtual shifting), sensors and power match, the smart fan, the workout player (it plays steps the backend expanded), FIT recording and encoding, live ride numbers (NP, IF, TSS and zone colour while riding), audio, the Edge remote, the companion link, HealthKit reading and the daily summary it reduces to, the EventKit calendar, writing the Zwift folder (the backend builds the files), multi-rider sign-in on one Mac, and the assistant's link into the app.

### API surface

Every path sits under `/api` on zephyr.houwert.dev, with no version: there are no old clients to keep working, so a route changes in place and `ZephyrAPI` changes with it. The routes below replaced the record sync directly; `/api/sync` and its Swift client were deleted when the Apple apps switched, with no compatibility layer. Request and response types live in `api/` (zod), which the backend and the web import; the Swift client mirrors them, checked by contract tests on recorded JSON. (confirmed by the maintainer, 2026-12-29)

| Area | Endpoints |
| ---- | -------------------- |
| Public | `GET /api/config` (the Clerk key and each provider with whether its OAuth app is `configured`), `GET /api/catalog` (with expanded steps), `GET /api/sample-plans?hours=&focus=&tz=`, `GET /api/world/lobby` (who rides on Aeolia now, the same for everyone at the same moment, cached 30 s), `GET /api/world/challenges` (the week's community challenges with their participants; confirmed by the maintainer, 2026-12-31) |
| Challenges | `GET /api/challenges` (the week's challenges with the rider's progress, awarded from their uploaded rides), `POST /api/challenges/:id/join` (joins a running one, answering them all; confirmed by the maintainer, 2026-12-31) |
| Account | `GET /api/me`, `GET /api/profile`, `PATCH /api/profile` (field-level), `POST /api/onboarding` (builds the first plan) |
| Plan | `POST /api/plan/preview` (a custom swap's load and zone difference before it's made; observed), `GET /api/plan?from=&to=` (sessions, the weeks they fall in with phase, week in cycle and target load, revision, engine version, and `actions`: by session from today on, what the planner allows on it (Move to days, ride indoors, another like this, its strength swap), each refusal with its reason; ETag), `POST /api/plan/ops` (one intent with a client op id: move, swap, undo swap, another like this, ease, make longer, move for readiness, skip, break and end break, shape (with `forThisBlock`: the backend ends the nudges with the block), replan from rides, swap for a custom workout, undo by revision, and settings (training fields, bounded as onboarding bounds them, strength 0–2, re-planning the rest of this week and the weeks after; observed)), answering the new plan, what changed, any notice for a toast (coming back from a break), and any refusal with the planner's reason; a shape answers the days it rewrote and `heldBack`, each reason a plan rule held a nudge back (observed); `POST /api/plan/send {provider?, sessionIds?, workoutId?}` (the next seven days' rides, the sessions named, or one workout of the library for today indoors, built with the engine's planned workout at the rider's FTP and sent to each connected workout destination, Zwift only the indoor ones; observed), `PUT /api/plan/calendar/:provider {on}` (the coming week on a calendar provider exactly, or Zephyr's entries off, the toggle kept on the account; observed), `GET /api/plan/zwo[?sessionId=]` (the coming week's indoor rides, or one session, as Zwift files for the Mac's Zwift folder and sharing; observed), `GET /api/plan/calendar` (Plan in your calendar's events from today on, titles, notes and timed starts worded by the engine, for the apps to write to EventKit; observed) |
| Delivery | `GET /api/delivery`, `PATCH /api/delivery {autoSend?, pastRidesOffered?}` (the account's sending settings: send changed workouts after a replan, on by default; the services offered past rides; each destination's calendar toggle and when it was last sent to; observed) |
| Day | `GET /api/today` (readiness, today's sessions, advice, weather swaps, the outlook for the next four days' outdoor rides, the area's forecast for the next day and its name, each Health marker against its baseline, the FTP, what Start offers with nothing planned, block, week, form, level, coming up, recent; observed), `POST /api/checkins`, `GET /api/places?q=` (places by name from Open-Meteo's geocoding, rounded to about 11 km, for the training area; observed) |
| Progress | `GET /api/progress?range=` (fitness series, power curve, rider profile, eFTP and prediction, weekly load, totals, zones, bests), `GET /api/achievements` (XP, level, achievements, route badges, streak, the Garage's locks and next unlock, and the ride snapshot a ride's live progress is read off; observed), `GET /api/strength` (each exercise's last sets for the rider's equipment, the next target for every exercise of every strength session, the recent strength sessions and the count in the last 28 days; cached, so a strength session starts offline with them; observed) |
| Activities | `GET /api/activities` (without streams or tracks), `GET /api/activities/:id` (with its streams, the GPS track thinned to 400 points, `review`: the session it rode, the week's verdict and its compliance, the app's or scored here from an imported ride's power, and `zones`: its seconds per power and heart-rate zone; observed), `POST /api/activities/import?fileName=` (a .fit, .gpx or .tcx file from any platform read into the history, replanned from and forwarded to connected services that take rides; observed), `PUT /api/activities/:id` (a ride recorded or imported on a device: raw streams and claims, scored, judged and replanned from, answering with the stored activity, `review`, the server's verdict on its session, and `progress`, its XP, level, unlocks, badges and achievements; observed), `PATCH /api/activities/:id` (the rider's effort rating; observed), `POST /api/providers/:provider/import` (a Worker-linked provider's rides, imported and replanned from; observed), `PUT /api/fit/:id` (a ride recorded on a device; the backend decodes it, computes its summary and judges it again from the file, answering as the activity's upload does), `PUT /api/strength/:id` (a strength log: per-set reps (seconds for holds and carries), weight and completion, skipped and substituted exercises, the equipment and the session's effort; observed), `DELETE /api/activities/:id` |
| Workouts | `GET /api/workouts`, `GET/PUT/DELETE /api/workouts/:id` (custom, `custom-…` ids), `POST /api/workouts/import` (a file, parsed server-side, for every platform), `POST /api/workouts/preview` (a draft in the builder as notation or as the builder's blocks: the notation it saves as, the blocks read back, and the workout expanded with its load, IF and profile; observed); custom workouts come back with `template`, the workout expanded (observed), `GET /api/workouts/:id/zwo` (one workout as a Zwift file at the rider's FTP; observed) |
| Health | `PUT /api/health/days` (the iPhone's daily summaries only), `DELETE /api/health/days` (Health turned off: every summary goes; observed) |
| Zephyr Ride | `GET /api/world/routes` (public: the baked level's routes as `engine/catalog/world.json` holds them, written by `zephyr-island world-routes`; ETag), `GET /api/world/climbs` (public: Summit Isle's climbs in its gates' order, each with its id, route id, name, where it starts, its country and its published length, climbing, average and steepest gradient, from the same file; ETag; the same for everyone, and the ride engine seeds the same list offline; confirmed by the maintainer, 2026-12-31), `GET /api/world/events?day=&tz=` (public: the day's events, the same calendar for every rider, each with its route's name, distance, when its pen opens and closes, and its `field`: who's signed up, drawn from the lobby's roster by the event and its day), `GET /api/events?day=&tz=` (the rider's day: the events, each one's load and fit to their plan, the offers, their race category and their sign-ups), `POST /api/events/:id/signup` (signs up while the event takes riders, answering the event the ride engine runs and the day its field is drawn from); observed |
| World tiles | `GET /api/world/manifest` (public: the current manifest of the baked level's files, each path to the SHA-256 of its bytes; ETag by version, `no-cache`), `GET /api/world/manifest?v=<n>` (an earlier or later one, immutable), `GET /api/world/tiles/<hash>` (public: a level file by its hash, immutable, no IP limit); published and rolled back only by `backend/scripts/world-publish.ts` ([World tiles](world-tiles.md); confirmed by the maintainer, 2027-01-02) |
| World | `POST /api/world/kudos {to}` (a thumbs-up to a rider riding now; `{back: {id, inSeconds} \| null}`, one in three coming back; observed), `GET /api/world/segments` (your best on each segment with its trace, for the ride's ghosts; [Segment ghost and live results](segment-ghost.md); confirmed by the maintainer, 2026-12-31) |
| Changes | `GET /api/changes?since=` (a cursor over what changed, so a device refreshes only its stale caches; without `since`, only the latest cursor, for a device that has just loaded everything; observed) |
| Kept as they are | `/api/config`, `/api/routes`, `/api/providers/…` (`POST /api/providers/:id/authorize {client: "web"}` makes the callback return to `/app/connections` on this origin; observed), `/api/oauth/:provider/callback`, `/api/webhooks/:provider`, `/api/push/…`, `/api/fit/:id` |

### Backend shape on Cloudflare

- **One API Worker** (today's `zephyr` Worker, grown): routing, auth, rate limits, and the engine as a library it calls in-process; a replan is milliseconds of CPU. (confirmed by the maintainer, 2026-12-29)
- **D1** holds everything, with its own schema for the new model: profile fields, plan sessions, plan revisions, applied ops, activities, check-ins, Health days, custom workouts, progression and the changes cursor. (confirmed by the maintainer, 2026-12-29) **R2** keeps FIT files and route islands, and the world's tiles and manifests in a bucket of their own (`zephyr-world`, [World tiles](world-tiles.md); confirmed by the maintainer, 2027-01-02); **KV** keeps OAuth state, provider tokens (still encrypted with `TOKEN_ENCRYPTION_KEY`) and rate limits.
- **A Durable Object per rider** is only a write lock: it serializes everything that writes the plan (ops from any client, webhooks, the morning roll), so two clients never replan from the same revision at once. It keeps no data of its own; the data stays in D1. (confirmed by the maintainer, 2026-12-29)
- **Queues** carry slow work off the request: a webhook's new ride is fetched, decoded, summarised and replanned in a consumer; a FIT upload answers at once and replans behind it; provider backfills. (proposed)
- **A Cron Trigger** rolls each rider's plan forward and refreshes weather swaps each morning in the rider's time zone. (proposed)
- **The site.** The same Worker serves `web/`'s build as static assets: a landing page at `zephyr.houwert.dev/` and [Zephyr for web](web-app.md) at `/app`, as argus.houwert.dev serves Argus. The API stays under `/api` on the same origin, so the web needs no CORS. (confirmed by the maintainer, 2026-12-29)

### Repository layout

```
backend/             # the API Worker: routes, D1 migrations, queues, the rider Durable Object; serves web/'s build
engine/              # the TypeScript training engine: pure functions, no Cloudflare or DOM dependencies, vitest; catalog.json
api/                 # shared request and response types (zod) for backend/ and web/
web/                 # the landing page and Zephyr for web (Vite, React, zustand, Lucide)
Packages/ZephyrKit/  # Swift: what the ride needs live, plus the API client and caches
```

An npm workspace at the root ties `backend/`, `engine/`, `api/` and `web/` together; the catalog lives in `engine/catalog/`. (confirmed by the maintainer, 2026-12-29)

## States

Status: confirmed by the maintainer, 2026-12-29 backend decision

### Data ownership

| Data | Authoritative | On devices |
| ---- | ------------- | ---------- |
| Plan, revisions, nudges, swaps | Backend | Cached: from yesterday to four weeks out, with expanded steps and zones for every ride, so rides work offline |
| Profile and settings | Backend (field-level last write wins) | Cached; device-only settings (appearance, ride and trainer defaults, sensors, the Zwift folder, calendar on or off) stay local |
| Activities and FIT | Backend once uploaded; it recomputes a finished ride's numbers from the FIT and discards the device's figures (confirmed by the maintainer, 2026-12-29), and judges the ride itself: compliance against the planned session, the session's load, the route ridden and its segment efforts, from the ride's streams and the plan it holds; a device's event result is kept only as provisional and earns nothing ([Progression](../engine/progression.md), Judged rides; observed) | A recorded ride stays on the device until the backend accepts its FIT; its live compliance, session load, segment times and result are provisional, shown during and right after the ride until the backend's answer replaces them |
| Check-ins, strength logs | Backend once uploaded | Queued until accepted |
| Metrics, readiness, progress, achievements | Backend (computed) | The last answer, shown with its age |
| Health | Raw readings never leave the iPhone; the backend holds only daily summaries (HRV, resting HR, sleep, as synced today) and computes baselines from them | The iPhone reads HealthKit and reduces each day to its summary |
| Weather | Backend, from Open-Meteo for the rider's coarse training area (confirmed by the maintainer, 2026-12-29) | Not needed for swaps |
| Routes and islands | R2, as today | As today |
| Claude accounts (assistant) | Never on the backend | Mac only |

Privacy: everything above sits in D1, R2 and KV, which Cloudflare encrypts at rest; provider tokens are encrypted again by the Worker. The maintainer has said encryption at rest is good enough, so training data is not end-to-end encrypted. (confirmed by the maintainer, 2026-12-29)

### A client's connection

| State | Apple apps | Web |
| ----- | ---------- | --- |
| Online | Reads from the backend; refreshes caches on launch, on coming to the foreground and from the changes cursor; edits go up at once | Same, without a persistent cache |
| Offline | The cached plan, Today and session details; rides and strength sessions record and queue; check-ins queue; planner actions (move, ease, swap, shape, another like this, make longer, replan) are disabled with "Needs a connection"; Progress shows the cached numbers with "Updated 2 h ago"; How it went reads "Waiting to sync" (confirmed by the maintainer, 2026-12-29) | A full-page offline state; nothing edits (see [Zephyr for web](web-app.md)) |
| Back online | Queued uploads go first, in order; the backend replans from them; the cached plan refreshes and a toast says what changed | Reloads the screen |
| Backend error | The cached data with a danger line "Couldn't reach Zephyr" and Try again | The screen's error state |
| Op refused | The plan stays; a toast gives the planner's reason, as today | Same |

## Rules

Status: confirmed by the maintainer, 2026-12-29 backend decision

- [Mac] [iPhone] [Web] Given any client, when it shows the plan, then the plan comes from the backend and every client shows the same revision once refreshed. test `SyncTests.swift#aRideRecordedOfflineWaitsThenGoesUp`, test `mock.test.ts#seeds a rider and answers Today and plan ops without node or a network`
- [Mac] [iPhone] Given the rider is offline, when they ride a planned session, then it plays its cached expanded steps in ERG and the ride uploads when the connection returns. test `SyncTests.swift#aRideRecordedOfflineWaitsThenGoesUp`
- [Mac] [iPhone] Given the rider is offline, when they try a planner action, then it is disabled and says "Needs a connection", and the cached plan doesn't change. test `SyncTests.swift#planningOfflineNeedsAConnection` (confirmed by the maintainer, 2026-12-29)
- [Mac] [Web] Given a ride in Zephyr Ride, when the world's riders show, then who rides comes from `GET /api/world/lobby`, the same for everyone at the same moment, asked once a minute; offline the ride engine works out the same lobby itself; a thumbs-up given back goes to `POST /api/world/kudos`. test `world.test.ts#is public, the same for everyone at the same moment, and briefly cached`, test `world.test.ts#takes a thumbs-up from a signed-in rider and now and then gives one back`, test `lobby_golden.rs#the_offline_lobby_is_the_backends`, test `world.golden.test.ts#is the frozen golden, so the ride engine's offline lobby is the same` (observed)
- [Mac] [iPhone] [Web] Given Zephyr Ride's world, when a client needs the level, then it asks `GET /api/world/manifest` and fetches each file from `GET /api/world/tiles/<hash>`, tiles never built on a device, a running ride keeping its manifest ([World tiles](world-tiles.md); confirmed by the maintainer, 2027-01-02). test `worldTiles.test.ts#answers the current manifest, or an earlier one by version`, test `worldTiles.test.ts#serves a tile by its hash with long cache headers`
- [Mac] [iPhone] [Web] Given the lobby or the route list shows the classic climbs, when it asks, then `GET /api/world/climbs` answers Summit Isle's climbs in their gates' order, the same for everyone, and offline the ride engine's seeded list is the same (confirmed by the maintainer, 2026-12-31). test `world.test.ts#lists Summit Isle's climbs to anyone in the gates' order, each with its classic route`, test `routes.rs#a_route_by_id_comes_in_the_format_a_ride_starts_from`
- [Mac] [iPhone] Given the apps show progress, fitness, eFTP, readiness and achievements, when they refresh, then the numbers come from `/api/progress`, `/api/achievements` and `/api/today`, and offline the last answer stays on screen. test `SyncTests.swift#progressAndAchievementsComeFromTheBackendAndStayOffline` (observed)
- [Mac] [iPhone] Given a device that has loaded everything, when it refreshes, then it asks `/api/changes` after its cursor and fetches only the caches those changes touch, Today and the day's events. test `SyncTests.swift#aRefreshAsksOnlyForWhatChanged`, test `planning.test.ts#lists what changed after a cursor, per rider` (observed)
- [Mac] [iPhone] Given queued rides and check-ins, when the connection returns, then they upload in the order they happened and the plan refreshes once after the replan. test `SyncTests.swift#aRideRecordedOfflineWaitsThenGoesUp`
- [Mac] [iPhone] Given queued writes, when a refresh and new writes try to send them at the same moment, then one flush sends them, each write going up once and leaving the queue once. test `SyncRaceTests.swift#concurrentFlushesSendEachWaitingWriteOnce` (observed)
- [Mac] [iPhone] Given a refresh in flight, when the rider changes a setting (an FTP accepted from a test), then the change stays on screen: profile answers asked before it no longer land, and the next answer confirms it. test `SyncRaceTests.swift#aLoadFromBeforeAnAcceptedFTPDoesNotUndoIt` (observed)
- [Mac] [iPhone] Given a refresh in flight, when a change that needs one more (a saved workout, the Garage's look) asks for a refresh, then it waits for the running one and one more pass, so the change shows when it returns. test `SyncRaceTests.swift#aSettingSavedDuringARefreshShowsOnceItIsDone` (observed)
- [Mac] [iPhone] [Web] Given two clients send an op against the same revision, when the backend applies them, then it applies them one after the other against the latest plan and answers each with the plan it produced or the planner's refusal. test `riderLock.test.ts#runs writes one after the other, even when one fails`
- [Web] Given a rider who hasn't onboarded, when a client sends a plan op, then it is refused with the reason and nothing changes. test `engine.test.ts#refuses plan ops before onboarding with the reason, and remembers the answer`
- [Mac] [iPhone] [Web] Given a ride, rating, deletion or check-in that replans, when the backend answers, then it gives the replan's messages beside the sessions it changed, for the re-plan banner. test `history.test.ts#reviews an imported ride against the session it rode: compliance scored from its power and the week's verdict` (observed)
- [Web] Given an op the planner refuses, when the backend applies it, then the plan keeps its revision and the answer gives the planner's reason. test `engine.test.ts#refuses a move into a day that has gone, keeping the plan`
- [Web] Given the rider's training area, when Today asks for weather swaps, then the backend reads Open-Meteo for the area rounded to about 11 km, caches it an hour, and shows no swaps when it can't be had. test `engine.test.ts#offers weather swaps for a wet weekend from Open-Meteo, and applies the indoor one`, test `engine.test.ts#answers Today without weather when Open-Meteo fails`
- [Web] Given a ride file, when the web uploads it, then the backend reads a FIT with the engine's reader and a GPX or TCX into the same per-second ride (gaps up to a minute filled, laps kept), files it under the `manual` source with an id from its start, scores it and replans; the same file twice is one ride, and a route or unreadable file is refused with the reason. test `rideImport.test.ts#imports a FIT, a GPX and a TCX into the history, scored and replanned, and the same file twice only once`, test `rideImport.test.ts#reads a TCX file's laps, watts and heart rate`, test `rideImport.test.ts#says why a file can't be imported` (observed)
- [Mac] [iPhone] [Web] Given any client's replan (an op, a ride, a rating, a check-in, a new day), when it's applied, then the backend sends each connected push destination the upcoming rides that changed since it last sent them, unless the account turned auto-send off, and puts the week on any calendar the account turned on again when it changed. test `delivery.test.ts#after a replan sends each connected destination only the rides it changed, unless auto-send is off`, test `delivery.test.ts#keeps the calendar toggle on the account, and puts the week on it again after any client's replan` (observed)
- [Mac] [iPhone] [Web] Given a ride file imported from any client, when the backend has read it, then it keeps a FIT for later backfills and forwards the file to every connected service that takes rides. test `rideImport.test.ts#forwards an imported ride to each connected provider that takes rides, and keeps a FIT for later backfills` (observed)
- [Mac] [iPhone] [Web] Given a custom workout swapped into planned sessions, when it's saved again or deleted, then the backend rescores those sessions or puts them back. test `engine.test.ts#rescores the sessions a saved workout is swapped into, and puts them back when it's deleted` (observed)
- [Mac] Given the Zwift folder, when the plan changes, then the Mac writes the .zwo files the backend built and builds none itself. test `ConnectionsTests.swift#zwiftFolderGetsTheIndoorWeek` (observed)
- [Mac] [iPhone] [Web] Given Send workouts from any client, when the backend sends them, then it builds each ride as ZephyrKit's PlannedWorkout does (the engine's parity-tested port) at the rider's FTP, sends only to connected destinations (a calendar only through its own toggle), and reports a destination that failed without stopping the others. test `delivery.test.ts#sends the next 7 days' rides to Garmin and the indoor ones to Zwift, built as the engine builds them`, test `delivery.test.ts#says a destination failed without stopping the others`, test `workouts.golden.test.ts#exports every workout as .zwo and for delivery` (observed)
- [Web] Given a training area from any client, when the backend stores it, then only its position rounded to about 11 km is kept, and place search answers rounded positions. test `rideImport.test.ts#keeps the training area only to about 11 km, whatever a client sends`, test `rideImport.test.ts#finds places by name through Open-Meteo, rounded to about 10 km, and caches the answer` (observed)
- [iPhone] Given Health in readiness is on, when the iPhone syncs, then only the daily summaries go up, never raw samples. test `HealthAppTests.swift#withoutHealthKitTheMacShowsWhatTheIPhoneSynced`, test `planning.test.ts#takes only daily Health summaries, never raw samples`
- [Mac] [iPhone] Given a finished ride's FIT, when the backend accepts it, then it computes the ride's numbers from the FIT and the device's own figures are discarded. test `fit.test.ts#recomputes a recorded ride's numbers from its FIT and replans, the device's figures discarded`, test `fit.test.ts#reads a FIT that came before its record when the record arrives`, test `fitActivity.golden.test.ts#reads each recorded ride back as the app recorded it` (confirmed by the maintainer, 2026-12-29)

- [Mac] [iPhone] [Web] Given a ride uploaded with its own compliance, session load, segment times or race result, when the backend stores it, then it judges them from the ride's streams and the plan, keeps the result only as provisional, and answers with its verdict and what the ride earned, which the apps show in place of their own. test `history.test.ts#judges a Zephyr ride itself`, test `history.test.ts#answers an honest workout with its own verdict`, test `judge.test.ts#ignores a forged compliance and session load` (observed)

### Consistency

- The engine is pure: the same inputs (profile, history, check-ins, Health summaries, forecast, nudges, today's date and the rider's time zone) and the same engine version give the same plan. It reads no clock and no global random source; variety comes from a generator seeded by the plan and the date.
- Every plan revision records the engine version that produced it, so a bug report can name it.
- There is no on-device planner and no on-device metrics or progression for the screens: the apps show `/api/progress`, `/api/achievements` and Today's readiness as the backend answered (observed). The only Swift arithmetic left that overlaps the engine is what a ride needs live: its NP, IF and TSS, its records and time in zones on the summary, and the XP, level and badges it announces while riding, kept in step with the engine by shared fixtures.

### No drift during the port

- The engine specs (`spec/engine/`) are the contract for the TypeScript engine. Each `[Engine]` rule's proof moves from its ZephyrKit test to a TypeScript test as that rule is ported; `check-specs` already finds a test file by name, so `planner.test.ts#…` proofs work unchanged.
- Parity: a ZephyrKit test target wrote the outputs (plans, replans, metrics, readiness, expanded steps) for shared fixture riders to JSON; the engine's parity tests read the same fixtures and must match, within stated floating-point tolerances.
- When the apps switched, the Swift planner, its tests, its golden writers and `/api/sync` were deleted in the same change; nothing is kept alongside. The planning goldens (plans, replans, edits, the generator, weather swaps) are frozen as the engine's regression fixtures; Since progress and achievements moved too, so are the fitness, forecast, prediction, fatigue fit, critical power, rider profile, summary, readiness and progression goldens. `scripts/write-goldens.sh` still rewrites the ones whose Swift remains (library, load scoring, power curves, rides' facts, compliance, FIT; the world's routes come from the level, not Swift); the workout import and .zwo export goldens are frozen since their Swift went (observed, 2026-12-30).

## Interactions

Status: proposed

Not applicable: the backend has no UI. What riders see of it is in the States tables and in each screen's spec.

## Platform notes

Status: confirmed by the maintainer, 2026-12-29 backend decision

- **Mac and iPhone:** frontends that ask and cache. The training store keeps its shape for the views but fills from the API instead of generating, and its writes become ops or uploads. Riding is unchanged and stays fully offline.
- **Mac and iPhone, observed:** the training store caches the latest profile, plan and revision, history, custom workouts and Today per rider on disk, and refreshes them on launch, on coming to the foreground and after every change. Rides, strength logs, check-ins and Health days wait in an ordered queue while offline and go first when it returns; a write the backend refuses is dropped with its reason. Progress and achievements are cached beside them with the backend's changes cursor: a refresh asks `/api/changes` first and fetches only what changed (everything the first time, when a page of changes is full, and progress once the day has turned). Once an ask fails for want of a connection, planner actions show disabled; Today, Plan and Shape your training say "Needs a connection to change your plan" with Try again, and Progress says when its numbers were updated. A ride's XP, level and badges show on its summary once the backend has the ride. Sample plans need a connection and say so.
- **The mock, observed:** `-ZephyrMock YES` runs the backend itself, bundled by `npm run build:mock` into `backend/mock/zephyr-mock-backend.js` (the Worker's routes, engine and SQL on sql.js and in-memory bindings), in JavaScriptCore on a thread of its own, so its answers come off the main thread as the network's do, seeded with the fixture riders; no network. `-ZephyrMockBackend <path>` reads another bundle.
- **Mac:** the assistant's tools that change the plan go through the backend's ops like any other edit, and Undo sends an undo of the revision they made, which the backend refuses with its reason when a later change touched the same sessions (observed); Claude accounts stay on the Mac.
- **Web:** has no cache or queue; it needs the backend for everything.

### Nothing to migrate

Zephyr has never been live or used, so there is nothing to carry over or keep working: the new model replaces the old directly, with no cut-over, no compatibility layer and no data migration. (confirmed by the maintainer, 2026-12-29)

### Order of work

1. **Decide and document.** Confirm this spec and [Zephyr for web](web-app.md); update CLAUDE.md, the backend README and the engine specs' wording. Done.
2. **Skeleton.** The workspace layout, `api/` types, the planning routes under `/api` (501 where the engine isn't ported), the rider Durable Object, the D1 schema, the landing page and `/app`, CI for the workspace. Done.
3. **Port the engine with parity.** Library and notation first (smallest, and everything depends on it), then training load and metrics, zones and FTP, readiness, periodization and the week planner, replanning, nudges, progression, weather swaps. Each engine spec's proofs move as its rules pass parity. Done: `engine/` matches ZephyrKit on the goldens `scripts/write-goldens.sh` writes.
4. **Serve it.** Plan, Today, Progress, ops, uploads and webhook replans on the backend, behind the parity suite. Done, with ride uploads, ratings, deletions, provider imports and webhook rides replanning on the backend, and uploaded FITs decoded and the ride rescored from them.
5. **Switch the Apple apps.** The API client and caches in ZephyrKit, the offline queue, the "Needs a connection" states, and in the same change delete the Swift engine, `/api/sync` and the parity writer. Done: planning, progress, achievements and readiness come from the backend, refreshed through the changes cursor.
6. **Zephyr for web.** Read-only screens first (sign-in, Today, Plan, Progress, Library), then editing, onboarding, connections and settings.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Matches | Asks the backend for the profile, plan, Today, history, custom workouts, progress and achievements and caches them, refreshing through the changes cursor; every plan change is an op; offline, planner actions show disabled with "Needs a connection" |
| iPhone | Matches | As the Mac |
| iPad | Matches | As the iPhone |
| Web | Matches | Every screen is built on the API; see [Zephyr for web](web-app.md) |

Moved to the backend on 2026-12-30 (observed): Zephyr Ride's event calendar (the schedule, each event's load and fit to the plan, the offers and sign-ups), building and sending workouts (the delivery ledger and planned workout are gone from ZephyrKit), the calendar toggle and auto-send as account settings, sending after every replan from any client, the Zwift files (the Mac only writes them), workout file import (the Swift .zwo, .erg/.mrc and .fit readers are gone), ride file import with forwarding on every platform, rescoring a custom workout's swaps, and the training area asked in onboarding. Then (observed, 2026-12-30): weather (the apps show Today's swaps, outlook and forecast; WeatherKit and the device's forecast judging are gone, Core Location stays only for onboarding's Use my location), Health baselines (the iPhone sends daily summaries and shows Today's readings), Plan in your calendar's wording, what each session allows (the apps' local guards and the Edge's strength pick are gone), Undo by revision, the block end for Shape your training, coming back from a break, and Start's fallbacks and FTP with nothing planned or measured.

Drift: what the apps still work out on the device that the backend does or should (observed, 2026-12-30 audit; to move next):

- `TrainingStore+Compliance` scores an imported ride's compliance with ZephyrKit's `ImportedCompliance`; the backend's activity `review` already does.
- `SessionDetailView` and `SessionRideDetail` take a ride's verdict from ZephyrKit's `SessionReview`; the backend's `review` has it.
- `EffortRatingCard` previews an effort rating's load with `RPECalibration`; the backend rescores on the rating.
- `MaxSustainableEffort` caps a session's shown watts in the session detail and the ride's workout card.
- The assistant's reads (`ZephyrTools`) compute ramp rate, zone seconds and power curve merges from cached data.
- `TrainingBias`, `PlanDayChange`, `BlockMilestone` and `PlanBreak` remain in ZephyrKit as the shapes of backend answers plus display helpers; `RiderProfile.limiter(on:)` and `endLimiterIfBlockOver` still judge the limiter's block on the device.
- Ride-time code (the workout player, FIT recording, riding routes and events) moves to the Rust engine, not the backend; which routes exist and when events take place are the backend's (`/api/world/routes`, `/api/events`), so no client needs the engine to list them.

## Open questions

- None: the maintainer settled them on 2026-12-29 (offline actions, weather, storage, layout, one Worker, no migration, ride numbers from the FIT).

## Implementations

- Backend: `backend/src/router.ts`, `backend/src/worldTiles.ts`, `backend/src/planning/routes.ts`, `backend/src/planning/views.ts`, `backend/src/planning/workouts.ts`, `backend/src/planning/ops.ts`, `backend/src/planning/actions.ts`, `backend/src/planning/state.ts`, `backend/src/planning/weather.ts`, `backend/src/planning/review.ts`, `backend/src/planning/rideImport.ts`, `backend/src/planning/places.ts`, `backend/src/rideFiles.ts`, `backend/src/providers/delivery.ts`, `backend/src/providers/routes.ts`, `backend/src/riderLock.ts`, `backend/src/world.ts`, `backend/migrations/0007_delivery.sql`, `backend/migrations/0008_event_signups.sql`, `backend/migrations/0009_revision_plans.sql`, `backend/src/challenges.ts`, `backend/migrations/0010_challenge_signups.sql`, `api/src/challenges.ts`, `backend/src/site.ts`, `backend/migrations/0004_planning.sql`, `backend/migrations/0005_plan_state.sql`, `backend/migrations/0006_retire_sync.sql`, `api/src/index.ts`, `engine/src/index.ts`
- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI+Training.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI+Progress.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Refresh.swift`, `app/Zephyr/Zephyr/Components/NeedsConnectionNote.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Actions.swift`, `app/Zephyr/Zephyr/Utilities/LocalStore.swift`, `app/Zephyr/Zephyr/Domain/AppSession+PlanCommands.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI+Delivery.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Connections/ZwoFolder.swift`, `app/Zephyr/Zephyr/Domain/ConnectionsStore.swift`
- iPhone: `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI+Training.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI+Progress.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Refresh.swift`, `app/Zephyr/Zephyr/Components/NeedsConnectionNote.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Actions.swift`, `app/Zephyr/Zephyr/Utilities/LocalStore.swift`
- Mock: `backend/mock/entry.ts`, `backend/mock/d1.ts`, `backend/mock/providers.ts`, `app/Zephyr/Zephyr/Mocks/MockBackend.swift`, `app/Zephyr/Zephyr/Mocks/MockRiders.swift`
