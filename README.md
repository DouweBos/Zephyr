# Zephyr

# Zephyr: train like a pro, whatever the weather

Build the complete app in this run, not a scaffold. Platforms: iPhone and Mac (one multiplatform target; iPad comes along via the blueprint but is not a design focus). Bundle id prefix dev.houwert.zephyr.

## How to run this build (overrides the blueprint where they conflict)
- One-shot it. Do not stop to ask the user anything and do not wait for confirmations: not for specs, platform choices, names, integrations or design. Decide, note the decision in the final report, and keep going. Mistakes get fixed later.
- Specs: write each feature's spec before its code as the blueprint says, keep them `Status: observed`, and move straight on to building. List them in the final report for review.
- Integrations (Strava, Garmin, Zwift, Clerk, Cloudflare): build them fully against their documented APIs, behind interfaces, with Mock providers for previews, tests and dev launch flags. Do not wait for API keys, partner approval or live testing; the app must build, run and be fully usable with the mocks. Put every key, secret and approval needed in the final report.
- Work through the whole feature list below before release plumbing. Only stop early if you run out of time, and then report exactly what's left.

## Product
A cycling coach for getting steadily stronger the way pros train, with no event goal. Like JOIN's adaptive plans, but goal-free and continuous, with strength training and weather-aware swaps. Use our own name and branding only.

### Training model (ZephyrKit, platform-neutral, unit-tested)
- User picks a focus (all-round, climbing, sprint, endurance), weekly hours and per-day availability, equipment (gym/home/none) and whether they have a smart trainer.
- Continuous pro-style periodization: rolling polarized blocks (base → build → recovery week), each cycle nudging load up.
- Fitness/fatigue/form (CTL/ATL/TSB) from completed activities (power-based TSS, HR fallback).
- eFTP estimated from the mean-max power curve (critical power), no tests needed; zones update automatically.
- Weekly re-plan: missed, extra or tired days reshuffle the rest of the week.
- Workout library of ~150 structured sessions (endurance, tempo, sweet spot, threshold, VO2max, anaerobic, sprints), each with outdoor and indoor (ERG) variants, defined as data.

### Strength training
- 1-2 cyclist-specific sessions a week in base, maintenance in build (squats, deadlifts, lunges, step-ups, core, plyometrics), each in gym/home/no-equipment variants.
- Logged as sets × reps × weight with an estimated training load that counts toward fatigue.

### Weather swaps
- Forecast via WeatherKit for each planned outdoor session against user thresholds (rain chance, wind, cold, heat).
- When it fails: offer (1) the indoor version of the same session if they have a trainer, (2) a load-equivalent strength session, (3) moving it to a drier day this week. Swaps are one tap and reversible.

### Connections (all behind interfaces so more can be added)
- ZephyrKit protocols: `ConnectionProvider` (auth, status, capabilities), `ActivitySource` (fetch/pushed completed activities), `WorkoutDestination` (send planned sessions). One normalized `Activity` model (power, HR, cadence, GPS, laps). The planner never knows the source.
- Worker side: one module per provider (OAuth token exchange, webhook, mapping) behind a common provider interface and route pattern.
- Required in v1:
  - Strava: OAuth, activity import, webhook through the Worker.
  - Garmin Connect: OAuth, activity import, push planned workouts to the Garmin device via the Training API.
  - Zwift: via Zwift's partner Training/Link API (as JOIN does): import Zwift rides and keep the next 7 days of indoor sessions synced to Zwift automatically, with absolute watt targets from Zephyr's eFTP. Fallback that works without approval: on the Mac, write each indoor session as a `.zwo` into `~/Documents/Zwift/Workouts/<id>/` and keep it in step; on iPhone, share as `.zwo`.

### Indoor riding
- Smart-trainer control over Bluetooth FTMS on iPhone and Mac with ERG mode, live interval view (target watts, power, HR, cadence, time left, next interval), and saving the ride as an activity.

### Standout feature: Garmin Edge as a remote (port Freewheel)
- Port the proof of concept at /Users/douwe/Work/Houwert/Projects/Freewheel (read its README, garmin/ Monkey C app and mac/ Python server; it has no git history, read the files directly).
- Mac: reimplement mac/server.py + link.py natively in Swift as a CoreBluetooth peripheral in the Zephyr Mac app, keeping Freewheel's text protocol and 20-byte framing.
- Edge: move the Connect IQ app into `garmin/` in this repo, renamed to Zephyr, staying a generic page renderer (the Mac defines pages).
- Pages: Workout (current interval, target watts, time left, next; buttons: skip interval, pause ERG, ±5% intensity), Zwift controls, Media (Music/Apple TV from Freewheel), and "Swap to strength".
- Report the Connect IQ build/sideload steps and Bluetooth/Automation permissions.

### Accounts and backend (like Argus)
- Clerk sign-in (Apple, Google, email) on clerk.houwert.dev through a `ZephyrAuth` module using clerk-ios `ClerkKit`, modeled on Argus's `clients/apple/ArgusAuth` and `ArgusCore/Account`.
- Cloudflare Worker in this repo (e.g. `worker/`, TypeScript, wrangler) at zephyr.houwert.dev, modeled on Proteus's worker (apps/web/worker) and houwert.dev's `server/argus-account` (Clerk session verification, D1 migrations, rate limiting). Bindings: D1 (users, settings, plans, completed workouts, strength logs), R2 (FIT files), KV (rate limits, provider tokens). Include tests and a `wrangler dev` setup.
- Offline-first: plans are generated on-device in ZephyrKit and synced through the Worker; the Worker only holds secrets (OAuth exchanges) and webhooks.

## UI
Pretty, modern and Apple-Design-Award-worthy: native SwiftUI, platform-appropriate navigation (iPhone tab bar; Mac sidebar + toolbar), Liquid Glass materials where Apple's own apps use them, SF Symbols, Swift Charts for fitness/form, power curve and weekly load, smooth matched transitions, haptics on iPhone, full light/dark, Dynamic Type and accessibility labels. Use Mirage's design system as the starting point (/Users/douwe/Work/Houwert/Projects/Mirage: app/Mirage/Mirage/DesignSystem — Theme, CardSurface, Glass, GlassControls, HeroTransition, Banner, EmptyStateView, and its CLAUDE.md design rules), but a bit less splashy: calmer surfaces, restraint with glass and color, one confident accent, data-forward typography. Key screens: Today (the session, weather swap card, form), Plan (week and block), Session detail, Indoor ride, Strength session, Progress (fitness/fatigue/form, eFTP, power curve), Connections, Settings/onboarding. Realistic mock data so every screen looks finished in previews and with `-ZephyrMock YES`.

## Release
Mac via Sparkle (Developer ID), iPhone via TestFlight, per the blueprint. No StoreKit subscriptions in v1.
