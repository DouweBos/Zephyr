# Zephyr

Train like a pro, whatever the weather. Zephyr is a Mac-first cycling coach, with an iPhone app for planning and as your ride's companion, that gets you steadily stronger the way pros train, with no event to aim at: a continuous plan of rolling base, build and recovery weeks, strength work for cyclists, and sessions that swap themselves around the weather.

## Features

- **Adaptive, goal-free plan.** Pick a focus (all-round, climbing, sprint, endurance), weekly hours, the days you can ride, your equipment and whether you have a smart trainer. Zephyr lays out four-week cycles (base → build → recovery) that nudge your load up every cycle, and re-plans the rest of the week when you miss a session, ride extra or feel tired.
- **Fitness, fatigue and form** (CTL/ATL/TSB) from every ride, with power-based TSS and a heart-rate fallback.
- **eFTP without tests**, from your mean-max power curve with a critical-power fit; zones follow it automatically.
- **~150 structured sessions** (endurance to sprints), each with an outdoor variant (ranges and cues) and an indoor ERG variant.
- **Strength for cyclists**: squats, deadlifts, lunges, step-ups, core and plyometrics in gym, home and no-equipment versions; foundation sessions in base weeks, maintenance in build weeks, logged as sets × reps × weight and counted toward fatigue.
- **Weather swaps**: the forecast for each outdoor session is checked against your limits (rain, wind, cold, heat). When it fails, one tap rides it indoors, does a load-equivalent strength session instead, or moves it to a drier day. Every swap can be undone.
- **Connections**: Strava (import, live webhook), Garmin Connect (import, planned workouts sent to your device), Zwift (import and the next 7 days of indoor sessions in Zwift; without partner access, .zwo files kept in step in Zwift's workouts folder on the Mac, or shared from the iPhone).
- **Indoor rides**: control a smart trainer over Bluetooth FTMS in ERG mode, with a live interval view, on Mac and iPhone; the ride is saved as an activity.
- **Garmin Edge as a remote** (Mac): the Edge shows pages the Mac defines (workout, Zwift controls, media, swap to strength) and sends button presses back over Bluetooth.
- **Accounts and sync**: sign in with Apple, Google or email (Clerk); plans are made on-device and synced through Zephyr's Cloudflare Worker.

## Requirements

- macOS 15+, or iOS 18+ on iPhone
- Xcode 26+ to build (Swift tools 6.2)
- Node 20+ for the Worker and the spec check
- Rust (rustup, stable) for the ride engine the Mac renders rides with; Xcode's "Build Ride Engine" phase runs cargo

## Building from source

```sh
git clone https://github.com/DouweBos/Zephyr.git && cd Zephyr
swift build && swift test   # ZephyrKit
cd app/Zephyr
xcodebuild -project Zephyr.xcodeproj -scheme Zephyr -derivedDataPath build \
  -destination 'platform=macOS,arch=arm64' build CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=
open build/Build/Products/Debug/Zephyr.app --args -ZephyrMock YES
```

iOS simulator: `xcodebuild -project Zephyr.xcodeproj -scheme Zephyr -derivedDataPath build -destination 'generic/platform=iOS Simulator' build`. Tests: `... test -only-testing:ZephyrTests` on macOS. Use your own team and bundle id prefix in `app/Zephyr/Config/Zephyr.local.xcconfig`.

`-ZephyrMock YES` runs the whole app on fixtures (a rider four months into training, a rainy forecast, mock providers, mock sign-in with code `424242`), with no network.

The backend, engine, shared API types and web app are one npm workspace: `npm install && npm test` from the root, `npm run dev:backend` for the Worker with the site on :8787, `npm run dev:web` for Vite. See [backend/README.md](backend/README.md). The Edge app: see [garmin/README.md](garmin/README.md).

UX specs live in [`spec/`](spec/README.md); check them with `npx tsx scripts/check-specs.ts`.

## Architecture

```
Packages/ZephyrKit   UI-free engine: models, workout + strength libraries, metrics, planner, weather, connections, remote, trainer
Packages/ZephyrAuth  Clerk sign-in behind ZephyrKit's AccountAuthenticating
app/Zephyr/Zephyr    the SwiftUI app (one target for macOS and iOS)
backend/             the API Worker at zephyr.houwert.dev/api: Clerk verification, planning data (D1), the per-rider write lock, FIT files (R2), provider OAuth + tokens (KV), webhooks; serves the landing page and /app
engine/              the TypeScript training engine, ported from ZephyrKit spec by spec; the workout catalog
api/                 request and response types shared by backend/ and web/
web/                 the landing page and Zephyr for web (Vite, React, zustand)
garmin/              Connect IQ app: a generic page renderer for the Edge remote
ride-engine/         the Rust ride engine: builds and draws Zephyr Ride's world (wgpu), its ride and trainer ports
world/               the world's asset files and the Blender/Python tools that write them
```

The ride engine runs in Zephyr's process, linked as a static library, and draws into a Metal layer under the ride's SwiftUI HUD; it builds the world from Aeolia's design itself, and the app sends each frame's camera and riders. If it can't start or build the world the ride drops to the flat ride view, a calm 2D screen of the same ride. Why, and the order the rest moves in: [spec/composites/ride-engine.md](spec/composites/ride-engine.md).

### App directory structure

```
Zephyr/
├── Commands/        # Menu bar commands and ZephyrAction, dispatched through AppSession.handle(_:)
├── Components/      # Session card, workout profile, charts, metric tiles, weather card
├── DesignSystem/    # Theme, cards, glass, banners, empty states, hero transitions, haptics
├── Domain/          # AppSession and stores; platform services: WeatherKit, Bluetooth trainer, Zwift folder
├── Mocks/           # Mock trainer and weather for -ZephyrMock and previews
├── Models/          # App-only value types (tabs, preferences, launch options)
├── Remote/          # The Edge remote host: CoreBluetooth peripheral and its pages (macOS only)
├── Views/           # Today, Plan, Session, Ride, Strength, Progress, Connections, Settings, Onboarding, Account, Remote
├── Updates/         # Sparkle (macOS only)
└── Utilities/       # Persistence, formatting, haptics
```

### Key patterns

- **Planning on the backend**: the Worker's TypeScript engine plans for every client; ZephyrKit keeps what a ride needs live (simulation, trainer, sensors, FIT, the workout player, routes) and the metrics the dashboards read. The app only adds UI and platform services.
- **Protocol-driven**: views and stores depend on `AccountAuthenticating`, `ConnectionProvider`/`ActivitySource`/`WorkoutDestination`, `WeatherProviding`, `TrainerControlling`, each with a mock.
- **Ask and cache**: `TrainingStore` asks the backend (`ZephyrAPI`) and `LocalStore` keeps its latest answers on disk, so rides work offline; rides, strength logs and check-ins queue until the connection returns, and planner actions need one.
- **The planner never knows the source**: every provider maps to one normalized `Activity` (power, HR, cadence, GPS, laps).

### Data flow

```
Strava / Garmin / Zwift ─▶ Worker ─▶ ZephyrAPI ─▶ ConnectionsStore ─▶ TrainingStore ─▶ Views
Trainer (FTMS) ─▶ RideViewModel ─▶ RideRecorder ─────────────────────▶ TrainingStore
TrainingStore ⇄ ZephyrAPI ⇄ Worker (engine: plan, replans, weather swaps, Today) ; cached by LocalStore
TrainingStore: cached activities → fitness/fatigue/form, power curve → eFTP for the dashboards
```

## Releasing

Run the **Release** workflow on `main` with a `beta` or `production` channel. The version comes from the pending `.changeset/*.md` files (`"zephyr": minor` or `patch`); the build number is the run number.

- **Mac:** `fastlane mac release publish:false` builds, signs with Developer ID, notarizes and writes the zip, DMG, Sparkle appcast (signed with the Sparkle key) and deltas from the last two releases that houwert.dev/zephyr/updates serves; The build bundles the ride engine's asset files (`world/assets/generated` and `models`).
- **iPhone:** `fastlane ios testflight` builds with the App Store profile from match and uploads to TestFlight, in parallel and with the same version and build number.
- **Publish:** once both pass, `fastlane mac publish` tags the version, creates the GitHub release with the Mac assets and, for production, rolls the changesets into `CHANGELOG.md`.

One-time setup: `bundle exec fastlane ios testflight_setup` creates the App Store Connect app and its profile.

### To do before the first iPhone build

- [ ] Run `bundle exec fastlane ios testflight_setup` for `dev.houwert.zephyr` and `dev.houwert.zephyr.widgets`. Both App IDs and the App Store Connect record ("Zephyr Cycling Coach", since "Zephyr" is taken) already exist.
- [ ] Add `aps-environment` to `app/Zephyr/Config/Zephyr-iOS.entitlements` so push reaches the iPhone. The Worker's APNs key is already set.
- [ ] Keep a backup of the APNs and Sign in with Apple key (`AuthKey_WFBX9HR65M.p8`); Apple won't serve it again.
- [ ] Rename the App Store record before the first release, if wanted.

## TODO: to review

- [ ] Aeolia's west reshaped (island-design): review the Cove, Gull Head, Seal Bay, the High Dunes, North Hook and Tern Isle, the Old Isle round Isle Mere, and Newland Polder as the one flat piece. Calls to confirm: Gull Head at 255 m with 190 m cliffs (taller than the Vineyards' coast, Atlantic-headland scale); the climbs' even grades with a gentle start (pins at 80 m and 56 m), so Gull Head is a steady 4% and Isle Hill 2 km at 6%; Tern Isle reached out and back over its causeway, with a loop round the isle; the new names (Gull Head, the Gannets, Cove Point, Seal Bay, Westholt, Tern Isle, Isle Mere, Marsh Gate).
- [ ] Three of the west's ground views miss what they're named for: `gull-head-hairpins` sits on the straight heath ridge below the bends, and `seal-bay` and `cliff-top` show sandy fields and woods with no sea in sight. The views went with Zephyr World's recordings (world-switch); check those spots with `ride-viewer --route <id> --km <n>` instead, or bring Seal Bay Road and Cliff Top Road nearer the shore so the sea shows from the saddle.
- [ ] The west's new routes joined the group rides: the Old Isle in the Endurance Club, Gull Head in the Climbers' Club, Tern Isle in the Coastal Coffee Ride. The Westgate Points Race moved from the Outer Dyke and Old Isle to the Outer Dyke and Newland Ring: the reshaped Old Isle is 32 km and hilly, so it fitted only one lap in 75 minutes, and the points race is flat now.
- [ ] No new biome for the west: it uses the existing ones (heath on the headland, dunes with pine, meadow and beech wood, marsh, polder). A Dutch bulb-field or a machair biome would need paint in the renderers; worth it?
- [ ] Garage (113): done in the Rust ride engine. On the Mac the rider stands at the roadside on Polder Loop 3 km in, the camera circling them. Is that the right spot, or should the Garage get a stage of its own (a shed, a quay)? The iPhone keeps its RealityKit turntable.
- [ ] Rust ride engine on the Mac: rides, the Garage and gallery stills render in Rust (`ride-engine/`, built by Xcode's "Build Ride Engine" phase; needs `rustup` with the arm64 and x86_64 darwin targets), and since step 1 the engine builds the world itself from the design; the old renderer's project is deleted (`ride-engine/tools/perf-budget.sh` and `gallery-snapshots.sh` replace its perf budget and gallery). To decide:
  - The engine renders on the main thread, from the display link. Fine at 6–9 ms a frame on this Mac; a render thread would keep the UI smoother on slower Macs.
  - Gallery stills ignore the rider's own head being hidden in first person.
  - Routes: the Mac sends route JSON without the drawn curve's track and room, so the engine falls back to chords for them (step 3 moves routes to the engine).
- [ ] Ride engine looks: night, rain and dusk now match Zephyr World closely (rider lights, wet road reflections, hazy dusk). Rain grass and road are still a bit darker than the old renderer's were. Thatch, door, shutter and lantern colours on the modelled buildings are approximations.
- [ ] Island editor app: `cd ride-engine && web/build.sh && cargo run --release -p island -- serve --open` opens a browser editor with Map (edit the design), World (the modelled island in the Rust engine, ride a route, whole-island view) and Models (every model and model file with its levels and checks). Should it also open as a window in the Mac app? Model files show their glTF colours, not Zephyr World's foliage shaders; spectators show in bind pose.
- [ ] Event calendar: the Isle Hill Classic can now land on any race slot, so summit finishes aren't only at 11:00 and 20:00 any more (Summit Showdown keeps those). No echelon race, since riders don't feel the wind yet.
- [ ] Modelled buildings (112): fourteen buildings and landmarks are now glTF files in `world/assets/models/`, built by `world/tools/make_buildings.py`; town houses, farms and most climb props stay in Swift. Each modelled building's roof now keeps one clay shade, picked by where it stands. The town houses still built in Swift keep the 9 m grid.
- [ ] Every platform now sends workouts, keeps the intervals.icu calendar and imports workout and ride files through the backend; best guesses to confirm (observed in spec/composites/connections-screen.md and backend.md):
  - "Send changed workouts after a replan" is an account setting, on by default; the calendar toggle and the past-rides offer are per account, not per device.
  - Sending after a replan runs on the rider lock after every write, and Today re-checks once a day so a new day's ride goes out.
  - An imported GPX or TCX is forwarded to Strava and intervals.icu as that file; only a FIT is kept in R2 for later backfills.
  - The Zwift folder and .zwo sharing need a connection now (the backend builds the files); offline the folder keeps what it has.
  - Onboarding asks "Where you ride" on every platform; skipped on the Mac or iPhone, the forecast's location stands in as before.
- [ ] Garage bikes and the drop shop (spec/engine/equipment.md, every value unreviewed): tune the numbers. Frames: Allround (standard, free) ΔCdA 0 / 6.50 kg; Ascent (climbing, 30,000 drops, level 6) +0.002 m² / 5.85 kg, stages −0.06 kg each; Gale (aero, 40,000 drops, level 10) −0.008 m² / 6.90 kg, stages −0.001 m² each. Wheels: Alloy 30 (free) +0.003 / 1.85 kg; Carbon 50 (standard, free) 0 / 1.50 kg; Climb 30 (18,000, level 4) +0.002 / 1.25 kg; Deep 80 (25,000, level 5) −0.006 / 1.70 kg. Stages at 50/150/300/500 km on that frame; drops 20 a km and 2 a metre climbed, Zephyr Ride rides only; Hoops and Split kits 12,000 and 15,000. The best flat setup is about 1.8% faster at 250 W, the lightest about 1.2% faster up 8% (0.3% slower on the flat). Open: should the bike count in races (built: yes, as in Zwift)?
- [ ] Still worked out on the device, to move to the backend next: listed under Conformance in spec/composites/backend.md (imported compliance, session verdicts, the weather card's forecast check, RPE previews, the assistant's reads).
- [ ] Zephyr for web, phase 5 (no new migration; ships with the phase 3 deploy):
  - Activities now keep `distance`, `altitude` and a 400-point `track` in their D1 summary (for the web's speed and elevation charts and its map), about 100–200 KB more for a 4 h ride. Fine for D1's row limit, or should charts read the FIT in R2 instead?
  - The activity map is the track drawn on its own, with no tiles (no keys, nothing from another origin). Want OpenStreetMap tiles behind it? That needs the CSP's `img-src` and OSM's attribution.
  - The re-plan banner on the web shows only what this browser's own edits replanned; rides from a webhook show as "Your plan changed on another device". Should the backend keep the last replan's messages with the revision so every client can show them?
- [ ] Backend phase 3 leftovers (apps on `/api/progress`, `/api/achievements`, the changes cursor, offline states):
  - Readiness on the Mac and iPhone now comes from Today's backend answer. Offline the next morning, the readiness card has nothing until Zephyr reaches the server (yesterday's score isn't shown as today's). Fine, or show yesterday's with its date?
  - A ride saved offline shows its XP, level and badges on the summary only once it has gone up. The live ride announcements still work offline (RideProgressWatch).
  - "Offline" is set by the last failed request, not by watching the network: Try again on the "Needs a connection" line, coming to the foreground and the next change clear it. Worth an NWPathMonitor?
- [ ] FIT uploads (backend): a FIT that arrives with no ride record under its id is only filed ("waiting") and creates no ride until the record's PUT comes; the reader fills gaps up to 60 s between records unless the timer was stopped, treats indoor_cycling (sub-sport 6) as a virtual ride, and counts climbing past 1 m of noise. Confirm these, and whether a FIT upload should answer at once and replan in a queue (spec "Queues", proposed) instead of in the request.
