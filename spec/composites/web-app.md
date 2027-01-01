# Zephyr for web

The browser client: Zephyr's planning in any browser, from a phone to a desktop. It plans, reviews and edits the training (Today, Plan, Progress, the library, connections, settings), all through the [backend](backend.md). It gains Zephyr Ride through the [Ride engine](ride-engine.md) (confirmed by @DouweBos (owner), 2026-12-29 web rides later), and since 2026-12-30 rides a route or a workout in Aeolia in the browser, with Web Bluetooth trainers where the browser has it; no events, companion, Edge remote, Zwift folder or ride sounds. (observed; awaits Douwe's confirmation)

**Level:** composite<br>
**Leads:** iPhone for planning; the web follows it (the Mac where the layout has a sidebar)<br>
**Uses:** [Zephyr backend](backend.md), [Zephyr Ride](zephyr-ride.md), [Ride engine](ride-engine.md), [Telemetry](telemetry.md), [Account sign-in](account-sign-in.md), [Sample plans](sample-plans.md), [Today screen](today-screen.md), [Session detail](session-detail.md), [Plan screen](plan-screen.md), [Shape your training](shape-training.md), [Progress screen](progress-screen.md), [Achievements and levels](achievements.md), [Library screen](library-screen.md), [Workout builder](workout-builder.md), [Workout import](workout-import.md), [Connections screen](connections-screen.md), [Settings and onboarding](settings-onboarding.md)<br>
**Used by:** [Landing page](landing-page.md)

It lives at `zephyr.houwert.dev/app`, beside a landing page at `zephyr.houwert.dev` and the API under `/api`, all served by the backend's one Worker. The planning app is built on the live backend: every screen below, signed in through Clerk. (observed)

## Anatomy

Status: proposed

### Shell

1. Below 600 px wide (a phone): a top bar with the page title and the account menu, the screen, and a bottom tab bar with Today, Plan, Progress and Settings, as on iPhone. Library and Sample plans are reached from Plan, Connections from Settings.
2. From 900 px (a tablet or desktop): a sidebar with Today, Plan, Progress, Library, Sample plans, Connections and Settings, as on the Mac (and Zephyr Ride after Library (observed; awaits Douwe's confirmation)), and the screen in a content column centred at 720 px. Between 600 and 900 px the sidebar collapses to icons.
3. Signed out: Sample plans, Library and Sign in only, as the iPhone's read-only shell; the landing route is Sample plans.
4. A toast over the bottom edge (above the tab bar on a phone) for three seconds after an action.
5. Sheets for sign-in, Shape your training, the workout builder and import: a bottom sheet on a phone, a centred dialog from 900 px.
6. In Settings, a line "Ride with Zephyr for Mac or the iPhone app", linking the Mac download and the App Store.
8. **Zephyr Ride** ([Zephyr Ride](zephyr-ride.md)): the route list at `/ride` in the shell (from the backend's `/api/world/routes`, a skeleton while it loads; the engine loads only once a ride opens, observed), and the ride itself at `/ride/:routeId` filling the window over the shell, with no sidebar or tab bar; on a phone the list is reached from Today and Plan's session cards (Ride it) rather than a tab. (observed; awaits Douwe's confirmation)
7. Onboarding runs on the web too: a rider without a Mac or iPhone can build their first plan here, since the backend plans. (confirmed by @DouweBos (owner), 2026-12-29)

### Sign-in

The same methods as the Mac and iPhone ([Account sign-in](account-sign-in.md)): Sign in with Apple, Google, an email code, and username and password, through Clerk. Signing up with a username asks for a username and password, email optional; a forgotten password resets only by email, so only for an account that has one.

### Screens and what they keep

| Screen | Follows | Kept | Left out on the web |
| ------ | ------- | ---- | ------------------- |
| [Today](today-screen.md) | iPhone | Phase and week line, re-plan banner, readiness card with the morning check-in and Can't train, today's sessions with Another workout like this, readiness advice banners (Move it, Make it easier, Make it longer), the nudges line, weather swap cards, block, week, form and level cards, coming up, recent activities, Ease the next days, a Refresh button | Zephyr Ride events, Ride anyway, pull to refresh; a planned ride's Ride it opens Zephyr Ride with it (observed; awaits Douwe's confirmation) |
| [Session detail](session-detail.md) | iPhone | Summary, swap banner with Undo, the done card and How it went, Outdoor/Indoor picker, profile, steps, where to ride and the forecast, strength exercises (where the rider trains, each variant's name, cue, sets × reps and rest; observed), Share as .zwo (a download), Send to Garmin, Swap for your own workout | The start bar (a planned ride has Ride it instead, opening Zephyr Ride with it (observed; awaits Douwe's confirmation)), Ask Claude |
| [Plan](plan-screen.md) | iPhone; Mac from 900 px | Four weeks, the Shaped banner, drag to move this week's sessions, Move to in each session's menu, Plan actions (Send workouts, Re-plan from my rides, Ease the next days, Shape your training) | Nothing |
| [Shape your training](shape-training.md) | iPhone | All of it | Nothing |
| [Progress](progress-screen.md) | iPhone | Level card, range picker, fitness and power curve charts, rider profile, eFTP and prediction, weekly load, totals, time in zones, new bests, recent, activity detail with its map, stream charts, time in power and heart-rate zones, laps and "View on Strava"; a strength session's sets (observed) | The ride gallery and stills, Ask Claude |
| [Achievements](achievements.md) | iPhone | Level and badges | Garage unlocks are listed but say they're for Zephyr Ride |
| [Library](library-screen.md) | iPhone | Chips, search, your workouts, the catalog, workout detail with lengths and your targets, New workout, Import workout (a file picker, or a file dropped on the list); the Rides / Strength picker with the strength sessions and exercises, their filters and details (observed) | Start in Zephyr Ride and Ride it now are one Ride it, opening Zephyr Ride with the workout (observed; awaits Douwe's confirmation) |
| [Workout builder](workout-builder.md) | iPhone | All of it, with load and profile previewed by the backend | Nothing |
| [Workout import](workout-import.md) | iPhone | All of it, parsed by the backend | Nothing |
| [Sample plans](sample-plans.md) | iPhone | All of it; starting from one signs in, then onboards | Nothing |
| [Connections](connections-screen.md) | iPhone | Strava, Garmin, intervals.icu (with its calendar toggle and backfill offer), Import rides, Send the next 7 days; on the web also Import a ride file (.fit, .gpx, .tcx, picked or dropped) | The Zwift workouts folder (Mac only); Zwift as a provider shows when the backend offers it |
| [Zephyr Ride](zephyr-ride.md) | Mac | The route list with style chips, a workout carried from Today, its session or the library, the loading card, the HUD (power, heart rate, cadence, speed, distance, climbed, time, the workout card, the elevation profile), cameras, pause, end, the summary and its upload, Web Bluetooth devices and manual power (observed; awaits Douwe's confirmation); the three ways to start (Ride with a pacer, Free ride a route, Start a workout), the world's riders round every ride and the pacer's group line with "72 riding on Aeolia" (observed) | Matching a workout to a route, free ride, events, segments, the minimap, the Garage, names, weather, sound, the gallery, resuming, the companion (Zephyr Ride's Platform notes) |
| [Settings and onboarding](settings-onboarding.md) | iPhone | Account (name, email, Sign out), training, Strength (the Strength training switch, Sessions a week and Where, as on the iPhone; observed), available time, you, weather swaps, the Shape your training row, the training area for weather (a place searched by name, or Use my location, rounded to about 10 km), Appearance (System, Light, Dark, kept in this browser), Anonymous usage & crash reports, Show onboarding again, the version; onboarding's steps including Connect Strava | Health reading (a read-only line instead: "Readiness uses Health from your iPhone", with the last day it arrived), Plan in your calendar (later), trainer and sensors, Zephyr Ride, trainer defaults, Claude, Updates |

Left out entirely: ride events, the garage, the indoor ride (the flat view without the world) and strength session players (a strength session's detail says to start it in Zephyr on the Mac or iPhone; observed), the companion, the Edge remote, riders on one Mac (one account per browser), the assistant, and Health reading.

### Routes

Real paths under `/app`, so a link or a reload opens the same screen: `/today`, `/plan`, `/plan/shape`, `/sessions/:id`, `/progress`, `/progress/achievements`, `/activities`, `/activities/:id`, `/library`, `/library/:workoutId` (the Library itself taking `section`, `view`, `equipment`, `length=short|medium|long` and `focus`), `/library/strength/:sessionId` and `/library/exercises/:exerciseId` (both `?equipment=`), `/library/new`, `/library/yours/:id`, `/sample-plans`, `/sample-plans/:id`, `/connections`, `/settings`, `/onboarding`, `/sign-in`, and Zephyr Ride's `/ride` (`?session=<id>` or `?workout=<id>` carries a workout) and `/ride/:routeId` (the same, plus `trainer=mock` for the stand-in devices and `webgl=1` to force WebGL2). (observed; awaits Douwe's confirmation)

### Look

- Colours come from the apps' Theme tokens (Background, Surface, SurfaceRaised, Border, TextPrimary, TextSecondary, AccentColor, OnAccent, Success, Warning, Danger, Info, Zone1 to Zone7, ChartFatigue, ChartForm, StravaOrange), generated from the asset catalog into CSS custom properties for light and dark, so a token changes in one place. The fills (selection, accent, warning, danger, success, subtle) use the apps' opacities.
- Content sits in cards (radius 16, the apps' spacing scale of 4 to 32) on Background; one accent; colour carries meaning (zones, weather, form). Translucent blur only on floating chrome (the phone's tab bar, toasts, sheet headers), never on cards.
- Type: the system font stack (SF Pro on Apple devices), rounded semibold for page and card titles where the browser has it, tabular figures for every number.
- Icons: SF Symbols may not be used outside Apple platforms, so the web uses Lucide, mapped symbol by symbol to the apps' choices. (confirmed by @DouweBos (owner), 2026-12-29)
- Charts (fitness, power curve, weekly load, zones, workout profile) are SVG drawn from the same series the apps get, coloured by the zone, fatigue and form tokens.

## States

Status: proposed

| State | What shows |
| ----- | ---------- |
| Signed out | The read-only shell on Sample plans; personal actions open Sign in |
| Account loading | A spinner in place of the shell, so neither shell flashes |
| Signed in, not onboarded | Onboarding fills the window until Build my plan |
| Signed in, onboarded | The requested route, Today by default |
| Screen loading | The screen's cards as skeletons at their final size, never a default value |
| Offline | A full-page "You're offline. Zephyr for web needs a connection." with Try again, over the last screen dimmed; nothing edits |
| Backend unreachable or failing | The screen's cards give way to "Couldn't reach Zephyr" with Try again |
| Session expired | Sign in again, then back to the same route |
| An op refused by the planner | The plan stays; a toast gives the planner's reason |
| An op in flight | The control shows a spinner and the session dims until the backend answers; no optimistic move |
| Plan changed elsewhere | Returning to the tab, or every few minutes, refreshes the plan; a toast "Your plan changed on another device" when it did |
| Empty: no plan | "No plan yet" with Build my plan |
| Empty: no activities | Progress's "No rides yet" with Connect a service; Today without Recent |
| Empty: catalog unavailable | "Workouts need a connection" and Try again |
| Narrow (under 600 px) | Tab bar, one column, sheets from the bottom |
| Medium (600 to 900 px) | Icon sidebar, one column |
| Wide (900 px and up) | Sidebar, 720 px column; from 1200 px Plan shows each week as seven columns |

## Rules

Status: proposed

- [Web] Given any screen, when it shows, then it has no control that starts a strength session; a planned ride's only start is Ride it, which opens Zephyr Ride with it. test `today.test.tsx#shows skeletons until the backend answers, then the week line, today's session and Ride it`, test `plan.test.tsx#shows a ride's profile and steps in watts, Share as .zwo, and Ride it` (observed; awaits Douwe's confirmation)
- [Web] Given signed out, when a personal action runs, then Sign in opens and returns to the same place after. test `app.test.tsx#lands signed out on Sample plans with the read-only shell, and sends a personal route to Sign in`, test `samplePlans.test.tsx#signs in before starting a plan, then returns to onboarding with its focus and hours`
- [Web] Given the plan, when Plan shows, then it is the backend's latest revision, the same the Mac and iPhone show. test `plan.test.tsx#shows the backend's four weeks with their phases, and today's session linking its detail`
- [Web] Given an edit (move, swap, ease, shape, another like this, make longer), when the rider makes it, then it goes to the backend as one op and the screen shows the plan the backend answers, never a local guess; a refused op keeps the plan and toasts the planner's reason. test `plan.test.tsx#sends a move as one op and then shows the plan the backend answers, never a local guess`, test `today.test.tsx#sends Another workout like this as one op and shows the planner's refusal, keeping the plan`
- [Web] Given the browser is offline, when any screen shows, then the offline state covers it and no edit is possible. test `app.test.tsx#covers the screen when offline, leaving nothing behind it to edit`
- [Web] Given any colour on screen, when it renders, then it comes from a Theme token's CSS property, in light and dark. no coverage: nothing yet checks that the CSS uses only token properties; the tokens themselves match the asset catalog, test `theme.test.ts#matches the apps' asset catalog in light and dark`
- [Web] Given an edit or an effort rating the backend replanned around, when Today shows, then a banner lists what the replan said it changed until the rider dismisses it, as the apps' re-plan banner. test `activity.test.tsx#sends the effort rating and shows what the replan changed on Today until dismissed`, test `plan.test.tsx#sends a move as one op and then shows the plan the backend answers, never a local guess` (observed)
- [Web] Given a done session or an activity that rode one, when it shows, then How it went gives compliance, load planned and done, the week's verdict, each work interval's target against the power ridden, and the workout's time in zones, from the backend's review (scored there from an imported ride's power). test `plan.test.tsx#shows a done session's ride and How it went from the backend's review`, test `activity.test.tsx#shows How it went with compliance, each interval against its target and the week's verdict` (observed)
- [Web] Given nudges applied in Shape your training, when the backend answers, then What changed lists its changed days, each opening its session, and "Held back by the plan's rules" each reason it gave. test `shape.test.tsx#applies as one shape op and shows the backend's changed days and what the plan's rules held back` (observed)
- [Web] Given an activity with streams or a GPS track, when its detail shows, then a chart per stream (power, heart rate, cadence, speed, elevation) with its average and highest, and the route drawn from the track with its start and finish; without them, neither. test `activity.test.tsx#draws a chart per stream with its average and highest, and the route from its track`, test `activity.test.tsx#leaves out the map and charts for an activity without a track or streams` (observed)
- [Web] Given an activity with power or heart rate, when its detail shows, then Time in zones gives its seconds per power zone (at the rider's FTP) and heart-rate zone (at their threshold) from the backend, laps when it has more than one, and "View on Strava" in Strava's orange when it came from Strava; without them, none. test `activity.test.tsx#shows time in power and heart-rate zones, the laps, and View on Strava for a ride from Strava`, test `activity.test.tsx#leaves out zones without streams, one lap, and the Strava link for a ride from elsewhere`, test `rideImport.test.ts#gives an activity's seconds per power and heart-rate zone` (observed)
- [Web] Given the tab is open, when it returns to the front or every four minutes, then it asks `/api/changes` after its cursor and reloads only the screens those changes touch (everything when a page is full or the day has turned), as the apps refresh; the first ask only takes the latest cursor. test `refresh.test.ts#takes the latest cursor first, then reloads only what changed after it` (observed)
- [Web] Given a link to any screen under `/app`, when it's opened or reloaded, then the app's page loads at that path and is kept out of search. test `site.test.ts#falls back to the app's page for a deep link under /app, kept out of search`
- [Web] Given any width from 320 px to a desktop, when a screen shows, then nothing scrolls sideways and every control stays reachable. no coverage: jsdom has no layout; checked by eye at 390 and 1280 px, light and dark
- [Web] Given the sign-in sheet, when it shows, then it offers Apple, Google, an email code, and username and password, as the apps do. no coverage: Clerk's component draws the methods from the instance's settings

### Accessibility

- [Web] Given any control, when a screen reader reaches it, then it has a label matching the apps' accessibility label. no coverage: the screen tests find controls by their labels, but nothing compares them with the apps'
- [Web] Given only a keyboard, when the rider uses Plan, then each session's menu offers Move to with the days the plan's actions allow, so dragging is never the only way. test `plan.test.tsx#offers Move to with only the days the plan's actions allow, so dragging is never the only way`
- [Web] Given text zoomed to 200%, when any screen shows, then it reflows without clipping. no coverage: jsdom has no layout
- Contrast meets WCAG 2.2 AA in both appearances; focus is always visible; motion follows reduced motion; zones and form never rely on colour alone (each has its label or number).

## Interactions

Status: proposed

- [Web] Given a session card, when the rider clicks or taps it, then its session detail opens at `/sessions/:id`. test `plan.test.tsx#shows the backend's four weeks with their phases, and today's session linking its detail`
- [Web] Given a session this week on Plan, when the rider drags it to another day (pointer or touch), then it moves by the planner's rules, or stays with a toast giving the reason. no coverage: jsdom doesn't simulate drag and drop; the drop sends the same op as Move to, whose test covers it
- [Web] Given Connect on a provider card, when the rider clicks it, then the provider's sign-in opens in the same tab and returns to `/connections` with the result as a toast. test `settings.test.tsx#starts Connect as a web sign-in and toasts the callback's result on return, clearing it from the URL`, test `providers.test.ts#returns a connect started from the web to /app/connections on its own origin, declined or connected`
- [Web] Given a provider without a registered OAuth app, when Connections shows, then its card says "Not available yet" instead of Connect. test `settings.test.tsx#shows a provider without a registered app as unavailable, not broken, and offers Connect for one that has` (observed)
- [Web] Given Share as .zwo, when the rider clicks it, then the browser downloads the workout file the backend wrote at the rider's FTP. test `plan.test.tsx#shows a ride's profile and steps in watts, Share as .zwo, and Ride it`
- [Web] Given a workout file dropped on the library, when the backend parses it, then it lands in Your workouts, or a red banner says why not. test `library.test.tsx#imports a dropped file through the backend, or shows a red banner saying why not`
- [Web] Given Send the next 7 days (Connections) or Send workouts (Plan actions), when the rider clicks it, then the backend builds the rides from today through the sixth day after at the rider's FTP, as the apps build them, and sends Garmin every one and Zwift the indoor ones; a calendar the rider opted into is synced too, and a toast says what each service took. test `connections.test.tsx#asks the backend to build and send the coming week, and says what each service took`, test `delivery.test.ts#sends the next 7 days' rides to Garmin and the indoor ones to Zwift, built as the engine builds them` (observed)
- [Web] Given a planned ride's detail, when a service that takes workouts is connected, then Send to <service> sends that ride on its day, as planned. test `plan.test.tsx#sends a planned ride to each connected service that takes workouts, built by the backend`, test `delivery.test.ts#sends one session to the provider named, and refuses a provider that isn't connected` (observed)
- [Web] Given intervals.icu connected, when the rider turns "Keep my plan on the intervals.icu calendar" on, then the backend puts the coming week on it and a toast says how many; while on, the backend syncs it again after every replan from any client; off, Zephyr's entries come back off. The toggle, "Send changed workouts after a replan" and the past-rides offer are the account's. test `connections.test.tsx#puts the coming week on the calendar when turned on, leaves keeping it in step to the backend, and takes it off`, test `connections.test.tsx#shows the calendar on when another device turned it on`, test `delivery.test.ts#puts the coming week on the intervals.icu calendar when turned on, and takes Zephyr's entries off when turned off` (observed)
- [Web] Given intervals.icu just connected for the first time in this browser, when Connections shows, then it offers once to upload the last 90 days of Zephyr rides; Upload rides sends them from the stored FIT files, Not now sends nothing. test `connections.test.tsx#offers the last 90 days of rides once on first connecting, and Upload rides sends them from the backend`, test `connections.test.tsx#sends nothing on Not now` (observed)
- [Web] Given Import rides, when the rider clicks it, then each connected service's rides from the last 90 days come in through the backend and Today's re-plan banner shows what the replan changed. test `connections.test.tsx#pulls each connected service's rides through the backend and shows what the replan changed on Today` (observed)
- [Web] Given a .fit, .gpx or .tcx file picked with Import a ride file or dropped on Connections, when the backend reads it, then the ride joins the history (the same file twice is one ride), is scored and replanned from, and Today's re-plan banner shows what changed; a file it can't read toasts why. test `connections.test.tsx#imports a ride file through the backend, then the replan banner; a refused file says why`, test `rideImport.test.ts#imports a FIT, a GPX and a TCX into the history, scored and replanned, and the same file twice only once` (observed)
- [Web] Given a training setting or strength changed in Settings, when the rider saves, then it goes to the backend as the settings op, which re-plans the rest of this week and the weeks after, as the apps do. test `settings.test.tsx#sends training changes to the planner as the settings op, and the rest as stamped profile fields`, test `settings.test.tsx#makes strength a clear choice: off sends 0 a week and hides its rows, on again restores the count and asks where` (observed)
- [Web] Given Settings' training area, when the rider searches a place by name or uses their location, then it is kept to about 10 km (rounded in the browser and again by the backend) and Today's weather swaps read the forecast there. test `settings.test.tsx#finds a place by name through the backend and keeps it as the training area, rounded`, test `settings.test.tsx#offers this browser's location, rounded to about 10 km before it leaves`, test `rideImport.test.ts#keeps the training area only to about 11 km, whatever a client sends` (observed)
- [Web] Given a hardware keyboard on the wide layout, when the rider presses ⌘1 to ⌘8 (Ctrl elsewhere), then the matching sidebar item opens. test `app.test.tsx#opens the sidebar's items with ⌘1 to ⌘8 or Ctrl` (⌘8 with Zephyr Ride's item: observed; awaits Douwe's confirmation)

## Platform notes

Status: proposed

- **Web:** rides through the [Ride engine](ride-engine.md) (confirmed by @DouweBos (owner), 2026-12-29 web rides later); what Zephyr Ride on the web leaves out so far is in [Zephyr Ride](zephyr-ride.md)'s Platform notes. (observed; awaits Douwe's confirmation)
- **Web:** no assistant, now or through a cloud model. It runs on the Mac through the rider's own Claude accounts and Zephyr has no cloud AI. (confirmed by @DouweBos (owner), 2026-12-29)
- **Web:** no Health reading (browsers have no Health access); readiness uses what the iPhone synced.
- **Web:** no calendar integration for now (EventKit is Apple only); an iCal subscription feed served by the backend comes later. (confirmed by @DouweBos (owner), 2026-12-29)
- **Web:** no offline cache or queue, unlike the apps: a ride rides on through a dropped connection once its files are in (the offline cover stays off the ride), but its upload waits on the summary's Try again for as long as the tab is open, and a closed tab loses it; a queue in the browser's storage is still to come. (observed; awaits Douwe's confirmation)
- **Web:** OAuth returns to `/app/connections` instead of the `zephyr://` scheme: authorize takes `{client: "web"}`, the backend records the return in the OAuth state as its own origin's `/app/connections` (never a URL the client sends), and the callback adds `status`, `provider` and `reason`. A forged or expired state can't name a return, so it falls back to the scheme. (observed)
- **Web:** drift from the Shell list: the phone's top bar shows Zephyr and the account's initials, not the page title (each page carries its own title); Sign in, Shape your training and the workout builder are pages at their routes rather than sheets, and the only sheets are Swap for your own workout and confirmations. (observed)
- **Web:** sending, the calendar, auto-send and the past-rides offer go through the backend as on the Mac and iPhone (`POST /api/plan/send`, `PUT /api/plan/calendar/:provider`, `GET`/`PATCH /api/delivery`). (observed)
- **Web:** an imported ride file's ride is the `manual` source, its id from its start time, and is forwarded to connected services that take rides, as on the apps. (observed)
- **Web:** the training area is asked in onboarding ("Where you ride") and changed in Settings, by searching a place (Open-Meteo's geocoding through `GET /api/places`) or Use my location, which the site's permissions policy allows for this origin only. The Settings line links Zephyr's home page until the Mac download and App Store pages exist. (observed)
- **Web:** the re-plan banner shows what this browser's own edits and ratings replanned; a ride arriving from another device or a provider's webhook replans unseen and shows only as "Your plan changed on another device", as the apps keep their banner in memory too. (observed)
- **Web:** the activity map is the GPS track drawn on its own, with no map tiles: no keys, nothing loaded from another origin, and it reads the same for a ride in Aeolia. The backend keeps each ride's track thinned to 400 points for it. (observed)
- **Web:** the effort rating ("How hard was it?", 1 to 10) sits on the activity detail; the session detail's Done card links there. (observed)
- **Web:** the library, workout detail, session detail, builder preview and the ride read every workout as the backend expanded it (`GET /api/catalog`, `GET /api/workouts`, `POST /api/workouts/preview`: steps with their zones, length, load, IF and time in zones), and Share as .zwo downloads the file the backend writes (`GET /api/workouts/:id/zwo`); the browser never parses notation or scores a workout, and imports only the engine's types, display tables and the ride HUD's live zone. test `workouts.test.ts#come expanded from the backend: nothing imports the engine's library or delivery code` (observed)

### Architecture

- **Planning:** the [backend](backend.md) plans for every client (confirmed by @DouweBos (owner), 2026-12-29 backend decision); the web is a frontend over its API, with no engine of its own.
- **Stack:** Vite, React and TypeScript with one zustand store per domain, as Argus's hosted web client is built, importing the shared `api/` types so every request is typed end to end; a small router on the History API. (confirmed by @DouweBos (owner), 2026-12-29)
- **Auth:** Clerk JS from the instance's frontend API at a pinned version with Subresource Integrity, as Argus's web client does; the session token goes to `/api` as a Bearer token like the apps', on the same origin.
- **Hosting:** `zephyr.houwert.dev/app`, with a landing page at `zephyr.houwert.dev`, following argus.houwert.dev: one Vite build with two pages (the landing page at `/`, the app at `/app/`), served as static assets by the backend's Worker, which falls back to the app's page for any path under `/app` so deep links and reloads work. Zephyr Ride's files (the engine's wasm and its worker scripts, Aeolia's design, the climbs, the baked level's tiles and the model files, about 110 MB in some 2,600 files, the largest 5 MB) are static assets too, under `/ride/<content hash>/`, cached for a year since the hash changes with them, and found through `/ride/manifest.json`; a build without the engine compiled says so on the ride screen. The CSP adds `'wasm-unsafe-eval'` for the engine. (observed; awaits Douwe's confirmation) Security headers on every response: a CSP allowing this origin's scripts, Clerk and Turnstile, and `connect-src` to this origin, Clerk and PostHog; no framing, sniffing or referrer; `/app` is kept out of search. Static privacy and terms pages at `/privacy` and `/terms`, linked from the landing page's footer, serve as the sign-in providers' required links. (observed) The API is same-origin under `/api`. (confirmed by @DouweBos (owner), 2026-12-29)
- **Theme:** a build script reads the asset catalog's colour sets into CSS custom properties, so the apps and the web share one source of truth.
- **Telemetry:** PostHog as the Mac and iPhone do it ([Telemetry](telemetry.md)): the shared Houwert project on the EU host, a random install id kept in local storage, never identified or linked to the account, no autocapture or replay. Every event, the heartbeat included, carries `product: "zephyr"` and `client: "web"`. "Just count me" (the default) sends one pageview per visit with only the product and app version; "Share anonymous data" (the Settings toggle "Anonymous usage & crash reports") adds screens as route patterns (never ids), the shared event names and scrubbed exceptions. Nothing on the never-sent list leaves the browser. (confirmed by @DouweBos (owner), 2026-12-29) Built, inert until the build has a PostHog key (`VITE_POSTHOG_KEY`). (observed)

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Not applicable | This spec is the web client; the Mac's screens have their own specs |
| iPhone | Not applicable | This spec is the web client; the iPhone's screens have their own specs |
| iPad | Not applicable | This spec is the web client; the iPad's screens have their own specs |
| Web | Drift | Shell, sign-in, onboarding, Today with the re-plan banner, Plan with session detail, Send workouts, How it went and Shape with its held-back reasons, Progress with achievements and activities (stream charts, zones, laps, the route, View on Strava and the effort rating), Library with workout detail, builder and import, Sample plans, Settings with the training area, Zephyr Ride (2026-12-30, awaiting Douwe's confirmation), and Connections (OAuth back to `/app/connections`, Import rides and ride files, Send the next 7 days, intervals.icu's calendar and backfill) are built on the backend, refreshed through the changes cursor; what differs from the apps is under Platform notes |

## Open questions

- None: Douwe settled them on 2026-12-29 (domain, stack, icons, calendar later, onboarding allowed, no assistant, PostHog telemetry).

## Implementations

- Web: `web/src/app/App.tsx`, `web/src/app/shell/`, `web/src/app/auth/`, `web/src/app/lib/`, `web/src/app/stores/`, `web/src/app/screens/`, `web/src/app/ui/HowItWent.tsx`, `web/src/app/ui/StreamChart.tsx`, `web/src/app/ui/RouteMap.tsx`, `web/src/app/ui/ActivityExtras.tsx`, `web/src/app/ui/TrainingArea.tsx`, `web/src/app/stores/connections.ts`, `web/src/app/stores/refresh.ts`, `web/src/app/ride/`, `web/scripts/ride-bundle.mjs`, `web/scripts/theme.mjs`, `web/scripts/dev-token.mjs`, `backend/src/site.ts`, `backend/src/planning/review.ts`, `backend/src/planning/rideImport.ts`, `backend/src/planning/places.ts`, `backend/src/rideFiles.ts`, `backend/src/providers/routes.ts`, `backend/src/providers/delivery.ts`
