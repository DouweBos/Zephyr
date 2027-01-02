# Zephyr

A Mac-first cycling coach built with SwiftUI, with an iPhone app for planning and as the ride's companion: continuous, goal-free pro-style training plans with strength work and weather-aware swaps, indoor ERG rides over Bluetooth, and a Garmin Edge as a remote on the Mac.

**Agent brief.** One multiplatform target (macOS 15, iOS 18; iPhone and iPad, `TARGETED_DEVICE_FAMILY` 1,2: the iPad with its own layouts on the Mac's sidebar at regular width, the iPhone's tabs at compact, never a scaled iPhone app). The Mac, iPad and iPhone draw and run rides in the Rust ride engine (`ride-engine/`, [spec](spec/composites/ride-engine.md)), which builds the world itself from Aeolia's design, runs the ride's physics, group, events, workout, trainer protocol, fan and controllers, and poses the riders and cameras; the app's `ZephyrRideSession` is a view model over it and CoreBluetooth only carries its bytes; `world/` holds only the asset files the engine reads and the Blender and Python tools that write them. Swift is only the apps: the route library, GPX import, the route builder, free rides and the island editor are the engine's (step 3; imports through `ride_engine_imports.h`, the app's `HTTPTransport` carrying only the downloads it asks for), Swift copies deleted as each step lands, so add nothing of that kind in Swift. The Build Ride Engine phase builds `ride_ffi` for the Mac, the iPhone and its simulator (rustup's `aarch64-apple-ios`, `aarch64-apple-ios-sim` and `x86_64-apple-ios` targets). The iPhone and iPad ride on the device (a stand or a handlebar holder, [spec](spec/composites/ride-on-device.md)) and are the companion to a Mac ride when not riding themselves. Build and test with the commands below, always with `-derivedDataPath build`. Drive the app headlessly with `-ZephyrMock YES` (fixture rider, history, forecast, mock providers and mock sign-in; no network): it runs the backend itself in JavaScriptCore, from `backend/mock/zephyr-mock-backend.js` (`npm run build:mock -w backend` after a backend change; `-ZephyrMockBackend <path>` for another copy). It gets the catalog from that backend too, expanded as `/api/catalog` serves it. Never sign in to real accounts (Claude included), run the real Claude CLI, connect real Strava/Garmin/Zwift accounts, write to a real Worker, or touch the user's `~/Documents/Zwift` while testing: use the mock, and a scratch dir under `/tmp` for files (`-ZephyrZwiftFolder /tmp/...`).

## Repository layout

```
Packages/ZephyrKit/     # the UI-free engine (training model, library, metrics, planner, weather, connections, remote, trainer)
Packages/ZephyrAuth/    # Clerk sign-in behind ZephyrKit's AccountAuthenticating; the only package importing ClerkKit
app/Zephyr/             # Zephyr.xcodeproj, app sources (Zephyr/), the iPhone widget extension (ZephyrWidgets/), tests, Config/Zephyr.xcconfig
backend/                # the API Worker at zephyr.houwert.dev (TypeScript, wrangler): /api, D1, the rider lock, OAuth, webhooks; serves web/'s build
engine/                 # the TypeScript training engine (being ported from ZephyrKit) and catalog/catalog.json
api/                    # request and response types (zod) shared by backend/ and web/
web/                    # the landing page at / and Zephyr for web at /app (Vite, React, zustand, Lucide)
garmin/                 # Connect IQ app for the Edge remote (Monkey C), a generic page renderer
spec/                   # UX specs, the source of truth for UX
scripts/                # render-icon.swift, check-specs.ts
fastlane/  .github/workflows/{release,ci}.yml  .changeset/
```

## Build and test

```sh
swift build && swift test                              # ZephyrKit, from the repository root
swift test --package-path Packages/ZephyrAuth          # ZephyrAuth (resolves clerk-ios)
npx tsx scripts/check-specs.ts                         # specs, from the repository root
npm install && npm test && npm run typecheck           # the TypeScript workspace (api, engine, backend, web), from the root
scripts/write-goldens.sh [SuiteName]                   # rewrites engine/test/golden/ from ZephyrKit's remaining Swift (TZ=Europe/Amsterdam); planning goldens are frozen
npm run build:ride                                     # ride_web (wasm) for /app's Zephyr Ride; build:web then bundles it under /ride/<hash>/
npm run build:web                                      # the landing page and /app into web/dist
npm run dev:backend                                    # the Worker with the site on :8787 (builds web/ first)
npm run dev:web                                        # Vite on :5173, /api proxied to :8787
cd app/Zephyr
xcodebuild -project Zephyr.xcodeproj -scheme Zephyr -derivedDataPath build -destination 'platform=macOS,arch=arm64' build
xcodebuild -project Zephyr.xcodeproj -scheme Zephyr -derivedDataPath build -destination 'platform=macOS,arch=arm64' test -only-testing:ZephyrTests
xcodebuild -project Zephyr.xcodeproj -scheme Zephyr -derivedDataPath build -destination 'generic/platform=iOS Simulator' build   # iPhone and iPad (one binary)
```

- **How to verify:** after any Swift change, also run the iOS simulator build; SwiftLint and the macOS build miss iOS-only breakage. The generic iOS build covers the iPad; to run it, `xcodebuild … -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5)' build` and check the layout at regular width, portrait and in Split View (compact).
- Launch with `open -n build/Build/Products/Debug/Zephyr.app`. Lint with `swiftlint` from `app/Zephyr`.
- For local builds without the maintainer's team, append `CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=` or set your own in `Config/Zephyr.local.xcconfig`.
- UI tests run only on request; they take over the screen.

Dev launch flags: `-ZephyrMock YES` runs on fixtures with mock providers, weather and sign-in. `-ZephyrTab today|plan|progress|library|connections|remote|settings|samplePlans|zephyrRide` picks the tab (Mac: sidebar item; `remote` is Mac-only). `-ZephyrOpenSession today` opens today's session. `-ZephyrAction <ZephyrAction rawValue>` (e.g. `startRide`, `replanTired`, `syncNow`) runs once launched. `-ZephyrOnboarding YES` shows onboarding. The mock starts signed in; `-ZephyrSignedIn NO` starts it signed out (read-only browsing: sample plans and the library). `-ZephyrMockOffline YES` fills the mock's cache at launch, then fails every request as offline (planner actions disabled with their reason, Progress from the cache). `-ZephyrRiders 2` (or 3) signs in that many fixture riders sharing the Mac (Sam, Alex, Robin; Robin not onboarded) and shows "Who's riding?" at launch; `-ZephyrRider <name>` starts as one of them without asking. Each rider's data lives under `Application Support/Zephyr/Riders/<id>/` and the `dev.houwert.zephyr.rider.<id>` defaults suite (the mock's in memory and `dev.houwert.zephyr.mock.rider.<id>`); Mac-wide settings stay in the standard defaults. `-ZephyrAppearance dark|light` forces an appearance. `-ZephyrCalendar YES|denied` starts Plan in your calendar on (an in-memory calendar that logs its would-be events) or refused. `-ZephyrHealth YES` (mock) starts with Health readings on in readiness: the fixture watch's HRV dips over the last four mornings. `-ZephyrLobby pacer|freeRide|workout` opens Zephyr Ride's lobby on that way to start, `events` on All events (`-ZephyrLobbyRoutes table` shows free ride's routes as the table). `-ZephyrGarage YES` (Debug) opens the Garage from the lobby. `-ZephyrRoute <route id>` opens Zephyr Ride on that route, `free-ride`, or `workout` (today's ride on its best route), riding straight away with the mock; `-ZephyrRouteKm <km>` starts it that far along (`-ZephyrRoute alpe-dhuez -ZephyrRouteKm 12` is up the hairpins). `-ZephyrPacer <name|id|W/kg>` starts in that pacer's group on their route, where they are at that hour (`-ZephyrPacer Marit`). `-ZephyrRideWorkout today|<template id>` starts that workout 30 s into the ride, as from the ride's controls. In Debug with the mock, `-ZephyrRideSpeed <n>` runs the ride and mock trainer n times faster (up to 60), `-ZephyrRideScript "120 workout today; 900 free; 1000 thumbs; 1500 end; fit /tmp/x.fit; done"` plays timed ride actions (`workout today|<id>`, `free`, `thumbs` (gives a thumbs-up back to the rider whose line shows), `erg`, `lap`, `skip`, `end`, `fit <path>`, `done`, `crash`) at ride seconds (`crash` quits without saving, as a crash would: the next launch offers the ride from its last checkpoint, kept under `-ZephyrCheckpointFolder <path>` or a temporary folder, and `-ZephyrUnfinishedRide resume|save|discard` answers the offer), and the mock trainer logs its ERG and SIM changes (`log stream --predicate 'subsystem == "dev.houwert.zephyr"'`). `-ZephyrRidesFullScreen NO` keeps the ride in its window. `-ZephyrEvent next-race|next-summit|next-group-ride|next-group-workout|<event id>` joins that event of Zephyr Ride's calendar, its pen counting down `-ZephyrEventPenS <s>` (20 by default, Debug and mock only); `watts <n>` in a ride script sets the mock rider's flat effort, to sit in a race's bunch, sprint or sit up; `rival <name|around|easier|faster>` picks a race rival, and `watch leader|rival|next|<name>` waits for your line, then watches the rest of the race in the world with live results (`watch done` leaves; the script's seconds run on past the line though the recording stops there); `shift up|down`, `difficulty <n>`, `descents <n>` (percent), `steady on|off` and `gears on|off` change the trainer feel for that ride only (`-ZephyrTrainerDifficulty 1`, `-ZephyrVirtualShifting YES` and friends set its defaults). `-ZephyrMockSensors YES` pairs the mock power meter (reading 3% over the trainer, so power match shows in the trainer log) and cadence sensor beside the mock trainer, and `meter off|on` in a ride script makes the meter drop out and come back; `press <button>` (`rightShoulder`, `a`, …) presses a hardware shifter's button through the rider's bindings; `camera first|roadside|drone|chase|high|side` changes the world's camera and `clean on|off` turns the clean view (every panel hidden) on or off; `snap` takes a gallery still through the camera showing, as P does, written under `-ZephyrGalleryFolder <path>` with the mock (a temporary folder otherwise). `-ZephyrMockSensors YES` also connects the mock smart fan (a KICKR Headwind), which logs each percent it's set to (category `MockFan`); `fan speed|hr|off|<percent>` in a ride script sets what it follows for that ride. `-ZephyrMockRoadFeel YES` makes the mock trainer take road feel as a NEO does, logging each change (`road feel <surface> <percent>`). `-ZephyrRoute workout` on a rest day takes the week's next planned ride. Zephyr Ride's island renders to `app/Zephyr/build/snapshots/world/` when `WorldSnapshotTests` (maps) run, the Garage's options from `GarageTests` (its stage draws in the engine on both platforms) and the iPhone companion from `RideRemoteSnapshotTests` and `RideCompanionTests`: look at them after changing the world, and check motion with `scripts/record-clip.sh <pid> <out-dir> [seconds]` (only that app's window: a sheet, 8 consecutive 60 Hz frames full size and a per-refresh motion series), never stills alone. The engine's world: `cd ride-engine && cargo test` (its `meshes` parity tests replay the frozen goldens of the app's former Swift builders), `cargo run --release -p viewer -- --design ../Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json --route <id> --km <n> <out.png> --assets ../world/assets` renders a still of it, `--light midday|cloudy|…` under an hour and weather, and `ride-engine/tools/perf-budget.sh` times fourteen built views at 1080p (midday and cloudy; two dense woods, two 50-rider bunches with fans, a portal gate's window and a tunnel mouth; the median of several rounds) and fails any frame span over 8.3 ms (120 Hz) or a mean span over 6.5 ms, a pass sum over 14.5 ms or a mean sum over 10 ms, or CPU encoding over 4 ms: rerun it after changing the renderer; every scenery model is a file under `world/assets/models/`, seen alone with `zephyr-island assets snapshot <id>`, and `ride-engine/tools/gallery-snapshots.sh` compares five of them with `ride-engine/tests/gallery/` (`--update` to accept). Release builds (and Debug ones with `ZEPHYR_BUNDLE_WORLD=YES`) bundle `world/assets/generated` and `world/assets/models` as `Resources/WorldAssets` and the baked level `world/level/aeolia` as `Resources/WorldLevel/aeolia`; Debug reads the repository's, or `-ZephyrWorldAssets <path to world/assets>` and `ZEPHYR_AEOLIA_LEVEL=<level folder>`. Zephyr Ride's level streams as world tiles by hash under the backend's manifest ([spec](spec/composites/world-tiles.md)): `-ZephyrMock` serves the checkout's level, `-ZephyrWorldServer http://localhost:8787` (Debug) fetches the manifest and tiles from `npm run dev:backend` instead, `-ZephyrWorldBundle NO` (Debug) reads no bundled level so every file streams, and `-ZephyrWorldCache <path>` keeps the cache there; `npm run world:publish -w backend -- ../world/level/aeolia` publishes a baked level's changed files and a new manifest to the local R2 (`--remote` is the real bucket: only the maintainer runs it), `world:rollback -- [--to <n>]` and `world:manifests` roll back and list. `node scripts/throttle-proxy.mjs` puts a throttled link (20 Mbit/s and 80 ms by default; `/__offline` and `/__online` drop and restore it) in front of `:8787` on `:8788`, and `scripts/measure-time-to-ride.sh <Zephyr.app> [route]` times a cold route's files through it. `-ZephyrZwiftFolder <path>` writes .zwo files there instead of `~/Documents/Zwift/Workouts`. `-ZephyrImportGPX <path>` (Debug) imports that GPX file into an island of its own and rides it; the mock imports only with `-ZephyrImportCache <dir>`, which keeps the islands and downloaded tiles there (otherwise Application Support and Caches); the ride engine's import tests (`cargo test -p world`) and the app's import and route builder tests read recorded tiles from `Packages/ZephyrKit/Tests/Fixtures/GPXImport/`. `-ZephyrBuildRoute "lat,lon;lat,lon;…[;loop][;build]"` (Debug) opens Zephyr Ride's route builder on those points, routed along the roads in turn, closed into a loop with `loop`, and built into its island and ridden with `build` (the mock routes only with `-ZephyrImportCache <dir>`; `-ZephyrBuildRoute "50.5186,5.24;50.505,5.21;50.49,5.25;loop"` is round Huy).

## Development Guidelines

- This is not a production app. Never plan or implement data migrations — just refactor directly.
- Prefer functions on ViewModels over writing to properties directly. This makes adding analytics easier later.
- ViewModels use `@Observable` and `@MainActor`. `AppSession` owns the stores (`TrainingStore`, `ConnectionsStore`, `WeatherStore`, `AccountStore`, the ride and the Edge remote); menus and `-ZephyrAction` go through `AppSession.handle(_:)`.
- Never move toolbar items out of `.toolbar {}` into the view hierarchy.
- One multiplatform target (macOS 15, iOS 18; iPhone and iPad). iPad layouts key off the size class (regular: the Mac's sidebar and two columns; compact: the iPhone's), not `#if`; the ride's device layouts off `RideDeviceLayout`. Keep platform splits in `#if os(...)` at the smallest scope, only at the edges: app shell, commands and menus, Sparkle, the Edge remote (CoreBluetooth peripheral, AppleScript), the Zwift folder, the companion's Live Activity (ActivityKit; its iOS-only `ZephyrWidgets` extension shares `Theme.swift` and the asset catalog). Domain code, ViewModels, the design system and the packages stay platform-neutral. Sparkle is macOS only. No platform frameworks in packages, no platform colors in views.
- Backend plus frontends: the backend (`backend/`, with the engine in `engine/`) plans for every client and holds the training data in D1; the Mac, iPhone and web ask it and the apps cache what it answers, so rides work offline. Nothing plans on a device: plan changes are ops, rides and check-ins are uploads that queue offline (`spec/composites/backend.md`). Keep `api/`, the backend's routes and `ZephyrAPI` in step.
- Zephyr Ride is built as if it were an online game with other users: the backend is the server and owns the world's shared data (Aeolia's route list, the event calendar and sign-ups, the lobby of riders and pacers, kudos, results), the same for every client at the same moment; the apps and the web show it without the ride engine, and the Rust engine only renders and simulates the ride from what the server hands it, falling back to the same seeded data offline.
- The API lives under `/api` with no version: Zephyr has never been live, so a route changes in place, with no compatibility layer. Nothing is migrated.

## ZephyrKit

`Packages/ZephyrKit` is the UI-free engine, re-exported by the root `Package.swift`. Its planner is gone to `engine/`, and the metrics, library and progress code the dashboards still read follow; the ride's runtime (simulation, trainer, sensors, the workout player, the recorder and FIT) is the ride engine's; Zephyr Ride's route library is the engine's (`ride_engine_routes`, installed at launch as ZephyrKit's `RouteBook`; ZephyrKit's tests build it from `world/level/aeolia/routes.json` with `TestRoutes`); free rides and imports are the engine's too; the event calendar is the backend's; the types the HUD and minimap show (`WorldMap`, `Route`, `ClimbData`) stay until the minimap draws from the engine. Every FIT the apps write (uploads, Export FIT) is the engine's (`ride_session_fit`).

- No SwiftUI, AppKit, UIKit, CoreBluetooth, WeatherKit or other platform frameworks, and no `#if os()`. It builds and tests on macOS without a simulator.
- All network I/O goes through `HTTPTransport`, so tests stub it. Providers are `ConnectionProvider` / `ActivitySource` / `WorkoutDestination`; the planner never sees a provider.
- Workouts are data: the catalog (workouts in `WorkoutNotation`, exercises, strength sessions) lives in `engine/catalog/catalog.json`, served expanded at `/api/catalog` (steps, duration, TSS, IF, zone time); add sessions there, not in code. No client parses notation or scores a workout. ZephyrKit tests read `Packages/ZephyrKit/Tests/Fixtures/served-catalog.deflate`: rerun `npx tsx engine/scripts/write-served-catalog.ts` after a catalog change (an engine test fails while it's stale).
- Keep `swift build && swift test` at the repository root green, along with the app's build and tests. Its `Package.swift` and the root one must keep the same targets and settings.
- Fix bugs found through the app in ZephyrKit, not around them in the app.

## Island editor

Aeolia's design (`Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json`) is edited through `zephyr-island` ([spec](spec/composites/island-editor.md)): every edit is a CLI command and an MCP tool, validated (roads joined and on land, grades, routes resolving, climbs intact, landmarks clear) and saved with only its own lines changed. Prefer it to hand-editing the JSON.

The tool is the Rust `island` crate (`ride-engine/crates/island`). `scripts/zephyr-island` rebuilds it when its sources changed and runs it (`cargo build --release -p island` in `ride-engine/` gives `ride-engine/target/release/zephyr-island`, about half a second a call).

```sh
scripts/zephyr-island help [<command>]                   # the commands, or one's arguments as a JSON schema
scripts/zephyr-island summary                            # counts, routes and problems: start here
scripts/zephyr-island move-road-point road=Ridgeway index=0 x=-3.25 y=1.35
scripts/zephyr-island render out=/tmp/map.png 'center=[-3,0.6]' span=3   # a PNG to look at
scripts/zephyr-island validate                           # exit 3 when it finds errors
scripts/zephyr-island serve --open                       # the editor app in a browser (needs ride-engine/web/build.sh once)
```

- Arguments are `key=value` (values parsed as JSON where they can be) or `--args '<json>'`. Edits save at once; `--dry-run` saves nothing, `undo` and `redo` work between runs, `--design <file>` (or `ZEPHYR_ISLAND_DESIGN`) edits another copy (default: the repository's file, found from the current folder).
- MCP (stdio): build once, then register with `claude mcp add zephyr-island -- <repo>/ride-engine/target/release/zephyr-island mcp --design <repo>/Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json`. Its `render` tool returns the map as an image.
- Its model is tested by `cargo test -p island` in `ride-engine/`, which also replays the frozen transcript of the retired Swift tool (`ride-engine/tests/golden/island/`).
- `ZEPHYR_AEOLIA_DESIGN=<file>` makes the world read another design (the app, ZephyrKit and the island tool's previews; `TEST_RUNNER_ZEPHYR_AEOLIA_DESIGN` for xcodebuild's tests), to render an edited copy without touching the shipped file.
- Experiment on a copy under `/tmp` and keep edits to the real design to deliberate ones.
- Map design passes follow `docs/MAP-DESIGN.md` (what a good map entails, and the checklist to run before showing a render).
- Assets: `zephyr-island assets list|show <id>|check [<id>]|snapshot <id> [--variant v] [--angle a] [--compare <id>] [--out png]` (MCP `assets_*`) lists the world's model files (`world/assets/generated/`, modelled ones in `world/assets/models/<category>/<id>.glb` with `_mid`/`_far` levels and a `<id>.json` sidecar), vets them against the budgets (`assets check` exits 3 on errors: run it on a new model file before the world uses it) and renders stills of them through the ride engine's renderer (`viewer::stage`), by id or by the `<kind>-<variant>` a file stands in for (`house-2`).

## ZephyrAuth

`Packages/ZephyrAuth` wraps Clerk (`ClerkKit`) behind `AccountAuthenticating`, modeled on Argus's ArgusAuth. Nothing else imports Clerk. The publishable key comes from the Worker's `/api/config` unless `ZEPHYR_CLERK_PUBLISHABLE_KEY` is set in the xcconfig.

## Assistant (Mac)

Claude beside every screen, as Atrium does it: the `claude` CLI pinned in `scripts/claude-version` is fetched by `scripts/fetch-claude.sh` into `vendor/claude/` (ignored) and embedded as `Contents/Helpers/claude` by the Embed Claude CLI build phase (Release fails without it; Debug skips it, or runs `-ZephyrClaudeCLI <path>`). The release lane fetches it and keeps Anthropic's signature. Runs never use the Mac's Claude login: each Claude account the rider adds has its own `CLAUDE_CONFIG_DIR` under their Claude folder, inherited Claude/Anthropic variables stripped (`ClaudeEnvironment`). No model goes through the Worker.

- Zephyr's tools are an MCP server on a loopback port with a per-launch token (`ZephyrTools`); reads come from the stores, every change is a `PlanCommand` through `AppSession.handle(_:)`, logged in `AssistantChangeLog` for Undo, destructive ones confirmed in the rider's next message. Claude gets only those tools plus read, web and to-do tools: no shell, no edits.
- The panel (`AssistantPanel`, docked by `DockedPanelSplit` in `RootView`) holds chats as tabs saved under the rider's Claude folder; answers link `zephyr://session|workout|activity|route|screen/…`, shown as reference cards; `@` mentions and Ask Claude buttons put items in the composer. `-ZephyrAction toggleAssistant` opens it.
- With `-ZephyrMock` the CLI never runs: a fixture Claude account (`-ZephyrClaudeAccount NO` for none) and `MockAssistantScript`, which replays stream-json calling the real tools.

## Design system

1. All colors come from `Theme` (asset catalog tokens, light and dark). No `Color.red`, `Color(red:)`, hex or platform colors in views. Zones and charts use `Theme.zone(_:)`, `Theme.fatigue`, `Theme.form`.
2. Content sits in cards (`.card()`, or `.panel()` for edge-to-edge lists) on `Theme.background`. Calm surfaces, one accent; color carries meaning (zones, weather, form), not decoration.
3. Glass only for chrome that floats over content, as Apple's apps use it (`.glass(in:)`, `GlassIconButton`, the ride controls). Never glass cards in scrolling content.
4. SF Symbols only, no emoji. Numbers use the `metric*` fonts or `.monoCaption` (tabular digits).
5. Reusable components live in `DesignSystem/` (tokens and primitives) or `Components/` (Zephyr-specific), each with a `#Preview`. Check both before building a one-off.
6. Every control has an accessibility label; layouts hold up at the largest Dynamic Type sizes. Haptics on iPhone go through `Haptics`.

## Specs (`spec/`) are the source of truth for UX

Same system as Argus's (`spec/README.md`): Zephyr for Mac leads; the iPhone app leads planning and the ride companion; the iPad follows the Mac at regular width and the iPhone at compact ([iPad](spec/composites/ipad.md)), and both devices ride through the engine.

- **Spec first:** a new feature or UX change starts with its spec (or the diff to it), confirmed with the person asking before code. Unattended runs write it as `Status: observed` for later confirmation.
- **Ship it with the code:** the commit that changes UX updates the spec and its Conformance table.
- **Backfill:** touching a feature or component without a spec → write one from what the leading platforms do today, all `observed`, and record any drift found.
- `npx tsx scripts/check-specs.ts` checks every spec's sections, proofs, links and paths.

### Engine specs (`spec/engine/`)

The training model is specced too: training load, FTP, zones, periodization, the week planner, replanning, the workout library, tests. Each parameter names its basis (`[E1]` evidence, `convention: …` or `unreviewed`), each rule is proved by a ZephyrKit test.

- A change to a model, parameter or planner rule updates its engine spec in the same commit. Fixes the evidence clearly supports, and spec/code drift, are made without asking; judgement calls are confirmed like a UX change.
- New parameters start `unreviewed`. Run the `sports-science-review` skill (`.claude/skills/sports-science-review/`) on the specs a change touches; it researches the literature, records sources and grades under Evidence, fixes what the evidence clearly contradicts, and leaves judgement calls as Open questions.

## Reviewing

Any review of a change, by an agent or a person, reads the spec diff in `spec/` before the code diff and blocks on:

- **A UX change without its spec.** New or changed behaviour with no spec diff, or a spec diff the code doesn't do.
- **A missing backfill.** A touched feature or component that has no spec yet.
- **Weak proof.** A tagged line whose cited preview or test doesn't check it, or a `no coverage` a preview or test could easily cover.
- **Unrecorded drift.** A platform behaving differently from its spec with no platform note, or a Conformance row the change made wrong.
- **Silent re-decisions.** A change to a `confirmed by` line without new sign-off from the engineer.
- **An engine change without its spec.** A changed parameter, model or planner rule in ZephyrKit with no matching `spec/engine/` diff, or a spec value that no longer matches the code.
- **The usual same-commit companions.** Changeset, tests, previews and docs for what the change adds.

## Release and changesets

Releases: run the Release workflow on `main` with a `beta` or `production` channel. The Mac leg runs `fastlane mac release publish:false` (version from the pending changesets, Developer ID, notarized, Sparkle appcast served through houwert.dev/zephyr/updates); the iOS leg runs `fastlane ios testflight` in parallel with the same version and build number; `fastlane mac publish` then tags and creates the GitHub release once both pass.

## Conventions

- Files under 500 lines, views under 300; split when approaching that.
- Commit when a thing is done. Every feature, fix or refactor gets its own commit the moment it works, with its spec, tests and docs, so each one stands alone and is revertable. If several unrelated changes have piled up in the tree, split them by hunk rather than committing one lump.
- Commit messages: Conventional Commits, `type(scope): subject`, one short lowercase subject.
- Comments explain why, in 1–2 lines, describing the code as it stands.
- Buttons, menu items and links never end in "…". While async work resolves, show a loading state instead of flashing a default.
- User-facing changes add a changeset: `.changeset/<name>.md` with front matter `"zephyr": minor` (new features) or `"zephyr": patch` (fixes), and a short note for users (a `- ` list for several). These become the release notes and set the version bump. Never write `major`: Zephyr stays 0.x until 1.0 is a deliberate decision, and the release lane rejects it.
- See `docs/CONVENTIONS.md` for protocols, naming and testing.
