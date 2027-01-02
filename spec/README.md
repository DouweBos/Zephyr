# Specs

Living documents describing how Zephyr's features look and behave, state by state, on every platform. They are the source of truth for UX: when two platforms disagree, the spec decides, and when the spec is silent, the leading platforms decide and the spec gets written.

## Leading platforms

Zephyr is Mac-first. **Zephyr for Mac** (desktop) leads: it plans, rides and renders the world. **The iPhone app** (phone) leads its own two roles: planning (Today, Plan, Progress, Library, Connections, Settings) and the ride companion, the live screen and controls for a ride on the Mac over the local network ([Ride companion](composites/ride-companion.md)). **The iPad** follows the Mac: its sidebar and keys at regular width, the iPhone's tabs at compact ([iPad](composites/ipad.md)). The iPhone and iPad also ride Zephyr Ride themselves through the ride engine, on a stand or in a holder ([Riding on iPad and iPhone](composites/ride-on-device.md)). (confirmed by the maintainer, 2027-01-01: iPad is supported with its own layouts, not a scaled iPhone app; riders can ride on an iPad on a stand or an iPhone in a holder, through the ride engine; replaces the 2026-12-28 "no iPad app" scope decision)

**Zephyr for web** (at zephyr.houwert.dev/app; only its scaffold is built) follows the iPhone for planning, and the Mac where its layout has a sidebar; it doesn't ride yet, and gains Zephyr Ride later through the [Ride engine](composites/ride-engine.md) ([Zephyr for web](composites/web-app.md); confirmed by the maintainer, 2026-12-29); its first Zephyr Ride is built: a route or a planned ride ridden in the island in the browser and uploaded as the apps upload theirs (observed; awaits confirmation). Planning moves to one [backend](composites/backend.md) that every client asks (confirmed by the maintainer, 2026-12-29 backend decision).

### Adding a platform

A new platform gets its tag (`[Web]`) and a row in every spec's Conformance table, Missing until built or Not applicable with the reason; its own platform spec says what it keeps and leaves out of each screen, and each screen's Platform notes gets a line for it.

A spec describes each leading platform's behaviour; where a platform doesn't have a feature, its Conformance row says Not applicable and why.

## Levels

- **Components** (`components/`) — one reusable piece: a card, a row, a chart. What it shows for each state of its data.
- **Composites** (`composites/`) — higher-order pieces built from components: a screen, a sheet, a sidebar. Which components they place, in what order, and how the arrangement changes with state.

- **Engine** (`engine/`) — the models and algorithms behind the screens: training load, FTP, zones, periodization, the planner, the workout library, tests. What they compute, every parameter with its basis, and the evidence for it.

A composite refers to its components instead of restating them, and specs link to each other freely (`[Session card](../components/session-card.md)`).

## Writing a spec

Copy [`_template.md`](_template.md). Keep it about what the user sees and does, not how it's built: no type names, file paths only under Implementations. `npx tsx scripts/check-specs.ts` (from the repository root) checks every rule below.

### Sections

Exactly these `##` sections, in this order (`###` subsections are free). Write "Not applicable." under one that doesn't apply, with the reason.

1. **Anatomy** — what it's made of, in order.
2. **States** — a table per aspect: each state the data can be in and exactly what shows. If a state is missing, platforms will each invent one.
3. **Rules** — the invariants that hold in every state, as tagged lines.
4. **Interactions** — what clicks, taps, menus and keys do, as tagged lines.
5. **Platform notes** — the deliberate differences, each with its reason.
6. **Conformance** — one row per platform: Leads, Matches, Drift, Missing, Not applicable or Unverified. Drift and Not applicable say what in the notes. Known drift is written down, not hidden; fixing it flips the row.
7. **Open questions** — what nobody has decided yet, each with who can answer it.
8. **Implementations** — where each platform builds it; the paths must exist.

### Tagged lines and their proof

Anything a test or a look at the app could check is a line tagged with the platforms it holds on, written as Given/when/then, ending in its proof:

```markdown
- [Mac] [iPhone] Given an outdoor session with rain forecast, when Today shows, then the weather card offers the indoor version first. test `WeatherTests.swift#optionsOfferIndoorStrengthAndADrierDay`
- [Mac] [iPhone] Given a planned session, when Today shows, then its card shows the name, duration and load. preview `Session card`
- [iPhone] Given a swap was applied, when the user taps Undo, then the original session returns. no coverage: swap undo isn't UI-tested yet
```

The tags are `[Mac]`, `[iPhone]`, `[iPad]` and `[Web]`. The proof is a `#Preview` by name (`` preview `Name` ``), a test file with an optional test name (`` test `File#name` ``), or `no coverage: <reason>`. Untagged bullets are plain facts and need no proof. The States tables describe appearance and need none either; the previews that show them are cited from Rules or Interactions.

### Status

Every section but Open questions and Implementations starts with a `Status:` line, so readers know what has been signed off:

- `Status: proposed` — written ahead of the code and not yet agreed; nothing is built to it yet.
- `Status: observed` — read from the code or seen in the running app; not yet agreed as intended. A backfill starts here, and it may record today's bugs.
- `Status: confirmed by the maintainer, 2027-01-02` — the maintainer agreed this is the intended UX; a contributor is named by handle and where (`confirmed by @name in 1a2b3c4`). Checked-in files never name the maintainer or describe them in the third person beyond "the maintainer".

One line that differs from its section gets a trailing `(proposed)`, `(observed)` or `(confirmed by @name)`. A guess is neither: it goes under Open questions.

## Engine specs

Copy [`_engine-template.md`](_engine-template.md). They follow the rules above with their own sections, in this order:

1. **Model** — what it computes from what, in plain words. Once a spec is reviewed, every decision with a number cites its source next to it (`[E1]`), links the spec that holds the evidence, or says `convention: <whose>`, so a reader sees why without cross-referencing the table.
2. **Parameters** — a `| Parameter | Value | Basis |` table. The basis cites evidence (`[E1]`), names a convention (`convention: Coggan TSS`), or says `unreviewed`. A number nobody has checked says so.
3. **Rules** — `[Engine]` tagged Given/when/then lines, each proved by a ZephyrKit test.
4. **Evidence** — `Last reviewed: YYYY-MM-DD` (or `never`), then the sources as `- [E1] Authors (year). Title. Journal. DOI or URL. Supports: … Grade: strong|moderate|limited|practice`, then anything the literature contradicts or leaves open.
5. **Open questions** and **Implementations**, as above.

The `sports-science-review` skill (`.claude/skills/sports-science-review/`) keeps Evidence current: it researches a spec's claims, fills in sources and grades, and proposes changes where the evidence disagrees with a parameter. A change to the model itself is a spec change like any other: confirmed with the engineer before the code moves.

## Workflow

1. **Spec first.** Before building a feature or changing a specced one's UX, write or update its spec: anatomy, every state, rules, interactions.
2. **Confirm with the engineer.** Show them the spec (or the diff to it) and get a yes on the UX before writing code; the sections they agree to become `confirmed by`. Questions about the UX are settled in the spec, not in the implementation.
3. **Build to the spec**, on every platform it names, in the same change.
4. **Ship the spec with the code.** The commit that changes the UX carries the spec change and the previews or tests it cites; its Conformance table says which platforms match.

## Reviewing

A review of a change that touches UX reads the spec diff before the code diff, then checks the code does what the lines say. It flags:

- A UX change with no spec diff, or a spec diff that doesn't match the code.
- A touched feature or component with no spec (backfill missing).
- A tagged line whose proof doesn't actually check it, or a `no coverage` that a preview or test could easily cover.
- A platform behaving differently from the spec without a platform note, or a Conformance row that the change made wrong.
- A section marked `confirmed by` that the change altered without new sign-off.

## Backfilling

Close gaps continuously:

- Touching a feature or component without a spec → write one for it in the same change, describing what the leading platforms do today, all `observed`.
- Touching one with a spec → check it still matches, and fix the spec or the code where it doesn't.
- Drift found anywhere goes into the Conformance table immediately, even before it's fixed.

## Index

### Composites

- [App shell](composites/app-shell.md)
- [Sample plans](composites/sample-plans.md)
- [Today screen](composites/today-screen.md)
- [Session detail](composites/session-detail.md)
- [Plan screen](composites/plan-screen.md)
- [Shape your training](composites/shape-training.md)
- [Library screen](composites/library-screen.md)
- [Workout builder](composites/workout-builder.md)
- [Workout import](composites/workout-import.md)
- [Indoor ride](composites/indoor-ride.md)
- [Zephyr Ride](composites/zephyr-ride.md)
- [Ride events](composites/ride-events.md)
- [Classic climbs](composites/climb-islands.md)
- [Imported routes](composites/imported-routes.md)
- [Zephyr World](composites/zephyr-world.md)
- [Model gallery](composites/model-gallery.md)
- [Modelled scenery](composites/modelled-scenery.md)
- [Ride gallery](composites/ride-gallery.md)
- [Flat ride view](composites/flat-ride-view.md)
- [Ride companion](composites/ride-companion.md)
- [Riding on iPad and iPhone](composites/ride-on-device.md)
- [iPad](composites/ipad.md)
- [Segment ghost and live results](composites/segment-ghost.md)
- [Island life](composites/world-life.md)
- [Garage](composites/garage.md)
- [Achievements and levels](composites/achievements.md)
- [Aeolia climates](composites/aeolia-climates.md)
- [Aeolia world design](composites/aeolia-world-design.md)
- [Island editor](composites/island-editor.md)
- [Island editor app](composites/island-editor-app.md)
- [Island level](composites/island-level.md)
- [Tunnels](composites/tunnels.md)
- [World tiles](composites/world-tiles.md)
- [Strength session](composites/strength-session.md)
- [Progress screen](composites/progress-screen.md)
- [Connections screen](composites/connections-screen.md)
- [Settings and onboarding](composites/settings-onboarding.md)
- [Anonymous usage data](composites/telemetry.md)
- [Plan in your calendar](composites/plan-calendar.md)
- [Account sign-in](composites/account-sign-in.md)
- [Riders on one Mac](composites/riders.md)
- [Edge remote](composites/edge-remote.md)
- [Assistant](composites/assistant.md)
- [Zephyr backend](composites/backend.md)
- [Zephyr for web](composites/web-app.md)
- [Landing page](composites/landing-page.md)
- [Ride engine](composites/ride-engine.md)

### Engine

- [Training load](engine/training-load.md)
- [FTP estimation](engine/ftp-estimation.md)
- [FTP prediction](engine/ftp-prediction.md)
- [Power and heart-rate zones](engine/power-zones.md)
- [Strength load](engine/strength-load.md)
- [Periodization](engine/periodization.md)
- [Week planner](engine/week-planner.md)
- [Replanning](engine/replanning.md)
- [Zone nudges](engine/zone-nudges.md)
- [Rider profile](engine/rider-profile.md)
- [Workout library](engine/workout-library.md)
- [Custom workouts](engine/custom-workouts.md)
- [Workout import](engine/workout-import.md)
- [Fitness tests](engine/fitness-tests.md)
- [Readiness](engine/readiness.md)
- [Training summary](engine/training-summary.md)
- [Ride simulation](engine/ride-simulation.md)
- [Segments](engine/segments.md)
- [Progression](engine/progression.md)
- [Equipment](engine/equipment.md)
- [Events](engine/events.md)
- [Power match and sensors](engine/power-match.md)
- [Smart fan](engine/smart-fan.md)
- [Route import](engine/route-import.md)

### Components

- [Provider card](components/provider-card.md)
- [Session card](components/session-card.md)
- [Workout profile](components/workout-profile.md)
- [Weather swap card](components/weather-swap-card.md)
- [Form card](components/form-card.md)
- [Week progress card](components/week-progress-card.md)
- [Trainer pairing](components/trainer-pairing.md)
- [Hardware shifters](components/hardware-shifters.md)
- [Smart fan](components/smart-fan.md)
- [Fitness chart](components/fitness-chart.md)
- [Power curve chart](components/power-curve-chart.md)
- [Profile fields](components/profile-fields.md)
- [Readiness card](components/readiness-card.md)
- [Block progress card](components/block-progress-card.md)
- [Stat ring](components/stat-ring.md)
- [Activity list](components/activity-list.md)
- [Training summary cards](components/training-summary-cards.md)
