# Settings and onboarding

Onboarding after the first sign-in (focus, time, equipment, the rider) builds the plan; Settings edits the same things later and re-plans from today.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Anonymous usage data](telemetry.md), [Profile fields](../components/profile-fields.md), [Account sign-in](account-sign-in.md), [Plan in your calendar](plan-calendar.md), [Garage](garage.md), [Trainer pairing](../components/trainer-pairing.md), [Hardware shifters](../components/hardware-shifters.md), [Shape your training](shape-training.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

Onboarding, one step a page with a progress bar and Back / Continue:

1. Welcome: what Zephyr does, no race date needed. Then, once per install (a second rider on the Mac skips it), Help improve Zephyr: "Just count me" and "Share anonymous data" cards in Argus's words, a "What we never collect" card, and the two choices in place of Continue; see [Anonymous usage data](telemetry.md). (observed)
2. Focus: all-round, climbing, sprint, endurance, Get started, Get back into it; Get back into it adds "Time off the bike" (Under a month, 1 to 3 months, Over 3 months), which sets how low the comeback starts ([Periodization](../engine/periodization.md)). Settings' Training section shows the same picker under Focus for Get back into it.
3. Time: hours a week and minutes available per weekday.
4. Equipment: smart trainer, then Strength: "Your choice: sessions for the gym, home or bodyweight, or none at all." and the [Strength fields](../components/profile-fields.md) (a Strength training switch, on by default at two a week; on, Sessions a week 1 or 2 and Where: Gym, Home or Bodyweight; a line saying what the choice means). (observed)
5. Where you ride (observed): the training area weather swaps read, a town searched by name through the backend or Use my location, shown as "Around Utrecht" and kept to about 10 km; optional, and without it there are no weather swaps until one is set, as on the web (Use my location asks for the device's location only when tapped).
6. The rider: weight, optional sex, optional FTP, heart rates.
7. Start from your real fitness (confirmed by the maintainer, 2026-12-29): a Strava card ("Imports your rides and their power", Connect Strava; connected, how many rides came in and the FTP they give, with a check), and where Health exists (iPhone) a "Use Health in readiness" card with what it reads and that readings stay on the phone; a line that both are optional and can be connected later. Build my plan (iPhone).
8. Mac: Ask Claude about your training, optional: Add Claude Account (or "Signed in as …" once added) and that one can be added later in Settings › Claude; Build my plan. See [Assistant](assistant.md). (observed)

Started from a sample plan, the focus and hours start at that plan's.

Settings, a grouped form:

1. Account: avatar, name, email, last sync, Sync now, Sign out; or Sign in.
2. Training, Strength, available time, you, weather swaps (see [Profile fields](../components/profile-fields.md)); after Training, a Shape your training row pushing [Shape your training](shape-training.md), its footer naming the active nudges or "More or less of each kind of training." (observed)
3. Health (signed in; observed). iPhone: "Use Health in readiness", off until the rider turns it on; on, a row each for HRV, Resting HR and Sleep with its state, an "HRV from" picker when more than one watch or ring wrote HRV (Latest, the default, or one source by name), and a footer saying Zephyr reads HRV, resting heart rate and sleep from Health whichever watch or ring wrote them, compares each with the rider's normal over the past month, that low HRV, raised resting HR or short sleep lower readiness a little while how they feel counts most, and that readings stay on the iPhone with only a daily summary syncing. Mac: each marker the iPhone synced, its latest value and normal with seven dots for the week, and a line saying it's today's or when it last came (then to open Zephyr on the iPhone); or a line saying to turn on Health in Zephyr on the iPhone (confirmed by the maintainer, 2026-12-29). See [Readiness](../engine/readiness.md).
4. Calendar (signed in; observed): "Plan in your calendar", off until the rider turns it on, keeping the planned sessions in a calendar of Zephyr's own; see [Plan in your calendar](plan-calendar.md).
5. iPhone: Services, with Connections and the workout library; then (signed in) Zephyr Ride, with the [Garage](garage.md). (observed) On iPhone and iPad, Zephyr Ride has "Frame rate": Auto (by default), 60 fps or 30 fps (battery saver), the fixed rate rides run at ([Riding on iPad and iPhone](ride-on-device.md)). (observed)
6. Trainer and sensors: a row opening the [Trainer pairing](../components/trainer-pairing.md) card on its own page, to pair the trainer, power meter, cadence sensor and strap and choose the power source, the [Smart fan](../components/smart-fan.md) card under it (observed), with the [Hardware shifters](../components/hardware-shifters.md) card below it. (observed)
7. Appearance: System, Light, Dark. Then Privacy: "Anonymous usage & crash reports", off by default, with what off and on send and what's never sent; see [Anonymous usage data](telemetry.md). (observed)
8. Mac: Zephyr Ride, with the [Garage](garage.md) (observed), "Full screen while riding" (on by default), "Names over riders" (on by default; observed), "Ride screen" (Simple or Advanced, Advanced by default; observed), Time of day (Day cycle by default), Weather (Clear by default), "Ride sound" (on) and a volume slider (observed), and a footer saying a ride takes the whole screen, Esc leaves it, names show each nearby rider's name and w/kg, what Day cycle (each ride starts mid-morning, a short night; observed) and Today's weather do, that time and weather never change resistance or speed, and that the ride's controls change them mid-ride.
9. Mac: Trainer, the defaults every ride starts with (observed): Trainer difficulty and Descent feel as 0–100% sliders in 5% steps, each with its value and "Default 50%"; Steady climb (off) and Virtual shifting (off); and a footer saying these shape only how the trainer resists when it rides the road, never speed, climbing recorded, ERG targets or training load, what each does and that - and = shift. Kept on this Mac, like the other Zephyr Ride settings; the ride's controls change them mid-ride ([Zephyr Ride](zephyr-ride.md)).
10. Mac (signed in): Claude, the rider's own Claude accounts for the assistant, with Add Claude Account (see [Assistant](assistant.md); observed).
11. Mac: Updates, with beta channel and Check for Updates.
12. Show onboarding again, and the version.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Account loading | Spinner in the account section |
| Signed out | Why to sign in, Sign in, Appearance and the version; no training fields |
| Signed in | Profile, sync status, Sync now, Sign out |
| Syncing | Spinner beside Sync |
| Health off (iPhone) | The switch only (observed) |
| Health on, reading | A spinner on each marker row (observed) |
| Health marker ready | Its value and "normal", "below normal" or "above normal", the strain side in warning; the normal range below and sleep's short nights in a row, as the backend compared the iPhone's daily summaries with the baseline it keeps (observed). Drift: HRV's source and sleep's deep and REM time no longer show, since the daily summary doesn't carry them |
| Health marker learning | "Learning your normal, N of 21 days" (observed) |
| Health marker with nothing this week | "Nothing this week" (observed) |
| Health on, nothing readable | "No data" on every row and a hint to allow Zephyr in the Health app under Sharing, Apps: Health never says whether access was refused (observed) |
| Onboarding, connect step, Strava not connected | Connect Strava (prominent) (confirmed by the maintainer, 2026-12-29) |
| Onboarding, connect step, importing | A spinner and "Importing your rides" (confirmed by the maintainer, 2026-12-29) |
| Onboarding, connect step, connected | "Connected · N rides · FTP 262 W" in green and a check (confirmed by the maintainer, 2026-12-29) |
| Health synced to the Mac | Each marker's latest value and normal, "Yesterday" or the weekday when it isn't today's, and seven dots for the week (strain side in warning, hollow for a day with nothing); a line saying it's today's, or when it last came and to open Zephyr on the iPhone (confirmed by the maintainer, 2026-12-29) |
| Onboarding, last step | "Build my plan" |
| Strength on | Strength training on, Sessions a week (1 or 2) and Where (Gym, Home, Bodyweight), and a line: on easy days with sets, reps and rest for where you train, up to two a week in base and one in build and recovery, since one a week keeps the strength while the riding is hardest, then where ("Gym: Barbell, machines and cables.") (observed) |
| Strength off | The switch alone and "Off: Zephyr plans and offers rides only. The library still has every strength session to do by hand." (observed; drift: the library has no strength sessions yet, see Open questions) |

## Rules

Status: observed

- [Mac] [iPhone] Given onboarding finished, when the plan is built, then this week and the next three exist with the chosen focus. test `SettingsTests.swift#onboardingBuildsAPlan`
- [Mac] [iPhone] Given fewer hours a week, when the setting changes, then the weeks from today on carry less load, and what's done stays. test `SettingsTests.swift#fewerHoursLowerTheWeek`
- [Mac] [iPhone] Given no smart trainer, when the weather rules out a ride, then indoor isn't offered. test `SettingsTests.swift#noTrainerMeansNoIndoorSwap`
- [Mac] [iPhone] [Web] Given strength training, when it shows in Settings or onboarding, then it's a clear choice: a Strength training switch and, only while it's on, Sessions a week (1 or 2) and Where (Gym, Home, Bodyweight); stored as strength a week (0 is off) and the equipment, bounded 0–2 by the backend in onboarding and the settings op alike. test `SettingsTests.swift#strengthIsOnOffThenHowManyAndWhere`, test `settings.test.tsx#makes strength a clear choice: off sends 0 a week and hides its rows, on again restores the count and asks where`, test `onboarding.test.tsx#walks the steps from a sample plan's focus and hours, and builds the plan on the backend`, test `engine.test.ts#opted out of strength through the settings op, nothing plans or offers strength; opting back in plans it`, preview `Strength on`, preview `Strength off`, preview `Onboarding card` (observed)
- [Mac] [iPhone] [Web] Given strength off, when anything plans or offers a session, then nothing plans or offers strength: no strength in the plan, no strength swap on a ride or in the weather card, no strength from Start with nothing planned, no strength nudge in [Shape your training](shape-training.md) ([Periodization](../engine/periodization.md)). test `SettingsTests.swift#optingOutOfStrengthDropsWhatsLeftAndEveryOffer`, test `engine.test.ts#opted out of strength through the settings op, nothing plans or offers strength; opting back in plans it`, test `shape.test.tsx#offers no strength nudge to a rider opted out of strength` (confirmed by the maintainer, 2027-01-01)
- [Mac] [iPhone] Given signed in, when anything changes on this device (a ride, a swap, a setting, a delete), then it syncs once the changes have settled for five seconds. test `SyncTests.swift#localChangesSyncAfterTheyCalmDown` (confirmed by the maintainer)
- [Mac] [iPhone] Given signed out, when the rider tries a planning change, then nothing changes and it says "Needs a connection": planning happens on the backend, which needs an account. test `SyncTests.swift#signedOutPlanningIsRefused` (observed)
- [Mac] [iPhone] Given signed in, when Zephyr comes back to the foreground at least 30 seconds after the last sync, then it syncs. no coverage: scene phase isn't driven in unit tests (confirmed by the maintainer)
- [Mac] [iPhone] Given Settings, when it shows, then every section is present. preview `Settings`
- [Mac] [iPhone] Given Trainer and sensors, when it opens, then the pairing card shows on its own page. preview `Trainer and sensors` (observed)
- [Mac] [iPhone] Given Health, when the section shows, then the iPhone shows the switch, each marker's state and the explanation, and the Mac what the iPhone synced. preview `Health settings`, preview `Health settings, off`, test `HealthAppTests.swift#withoutHealthKitTheMacShowsWhatTheIPhoneSynced` (observed)
- [Mac] [iPhone] Given each onboarding step, when it shows, then it has one question and Continue. preview `Onboarding`
- [Mac] [iPhone] [Web] Given onboarding, when it reaches Where you ride, then a place found by name or the device's location becomes the training area, kept by the backend to about 11 km. test `OnboardingConnectTests.swift#whereYouRideIsAskedBeforeTheRiderAndKeptToAbout10Km`, test `onboarding.test.tsx#walks the steps from a sample plan's focus and hours, and builds the plan on the backend`, test `rideImport.test.ts#keeps onboarding's training area only to about 11 km`, preview `Onboarding, where you ride` (observed)
- [Mac] [iPhone] Given Get back into it, when the focus is chosen in onboarding or Settings, then "Time off the bike" asks how long the break was, 1 to 3 months until answered. preview `Comeback break`, test `ReadinessBreakTests.swift#theCardAndTodaysLinesRender` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given an install that hasn't chosen yet, when onboarding shows, then the privacy step follows Welcome and either choice moves on; once chosen, no rider sees it again. preview `Onboarding, privacy choice`, test `TelemetryAppTests.swift#notSharingIsTheDefaultAndOnboardingAsksOnce` (observed)
- [Mac] Given onboarding on the Mac, when the rider step is done, then the optional Claude step follows and Build my plan works with or without an account. preview `Claude onboarding step` (observed)
- [iPhone] Given onboarding on an iPhone, when it reaches connections, then it offers Health beside Strava. test `OnboardingConnectTests.swift#healthIsOfferedBesideStravaWhereHealthExists`, preview `Onboarding connect` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given onboarding, when it's about to build the first plan, then it offers to connect Strava first so the plan uses real fitness. test `OnboardingConnectTests.swift#stravaIsOfferedRightBeforeThePlanIsBuilt`, test `OnboardingConnectTests.swift#connectingStravaBeforeThePlanImportsRidesFirst`, preview `Onboarding, connect step` (confirmed by the maintainer, 2026-12-29)
- [Mac] Given Health synced from the iPhone, when the Mac's Health section shows, then each marker shows its latest value, normal and the week's days, and says when it last came, asking to open Zephyr on the iPhone once today's is missing. test `HealthAppTests.swift#theMacShowsEachSyncedMarkersWeekAndWhenItCame`, test `SyncedHealthTests.swift#theMacSeesEachMarkersWeekAndWhenItLastCame`, preview `Health settings, synced from the iPhone` (confirmed by the maintainer, 2026-12-29)

### Decided

- The Mac shows more of the iPhone's Health state: each marker's week and when it last synced, not one line. (confirmed by the maintainer, 2026-12-29, second round)

## Interactions

Status: observed

- [Mac] [iPhone] Given signed in, when the user taps Sign out, then the session ends and sync stops. test `SettingsTests.swift#signOutEndsTheSession`
- [Mac] [iPhone] [Web] Given strength on, when the rider turns it off, then the strength still planned this week and every later one is dropped and the week re-plans from today, while what's done or logged stays; turned back on, it comes back at the count it had (two when there's none to restore) and is planned from the days left ([Replanning](../engine/replanning.md)). test `SettingsTests.swift#optingOutOfStrengthDropsWhatsLeftAndEveryOffer`, test `orchestration.test.ts#opting out of strength mid-week drops the strength left this week and after, keeping what's done`, test `orchestration.test.ts#opting in to strength mid-week plans it from today on, spaced, and in the weeks after`, test `settings.test.tsx#makes strength a clear choice: off sends 0 a week and hides its rows, on again restores the count and asks where` (confirmed by the maintainer, 2027-01-01)
- [Web] Given a training setting changed, when the rider saves, then it goes to the planner as the settings op, which re-plans the rest of this week and the weeks after, and the other fields as stamped profile fields. test `settings.test.tsx#sends training changes to the planner as the settings op, and the rest as stamped profile fields` (observed; it used to save them as fields and replan from rides, which left this week and the weeks already planned as they were)
- [iPhone] Given Health off, when the user turns on "Use Health in readiness", then Health asks for read access to HRV, resting heart rate and sleep (only then, never at launch), the markers are read, and today's summary counts in readiness and syncs. test `HealthAppTests.swift#optingInAsksForAccessAndALowHRVWeekLowersReadiness` (observed)
- [iPhone] Given HRV from more than one source, when the rider picks one under "HRV from", then HRV's baseline and today's marker come from that source only, and Latest goes back to the newest. test `HealthAppTests.swift#theRiderPicksWhichSourceHRVComesFrom` (observed)
- [iPhone] Given access refused in Health, when the markers are read, then each says No data and readiness is the load and check-in alone. test `HealthAppTests.swift#refusedAccessReadsAsNoDataAndReadinessIsTheCheckInAlone` (observed)
- [iPhone] Given Health on, when the user turns it off, then every synced marker is dropped and readiness goes back to load and check-in. test `HealthAppTests.swift#turningHealthOffForgetsTheMarkers` (observed)
- [iPhone] Given Health on, when Zephyr launches signed in or comes back to the foreground, then it reads Health again. no coverage: scene phase isn't driven in unit tests (observed)
- [Mac] Given the Mac, when the user turns off "Full screen while riding", then the next ride opens in the window as it is, its sidebar still folded away (see [Zephyr Ride](zephyr-ride.md)). no coverage: full screen isn't driven in unit tests
- [Mac] Given the Mac, when the user drags Trainer difficulty or Descent feel, then it moves in 5% steps from 0% to 100% showing its value and its default, and the next ride starts with it. preview `Trainer feel settings`, test `TrainerFeelRideTests.swift#theFeelNeverChangesTheWorldTheRecordingOrTheLoad` (observed)
- [Mac] Given the Mac, when the user turns on beta updates, then Sparkle also offers beta builds. no coverage: Sparkle is off in debug builds
- [Mac] Given an update from one of the last two releases, when Sparkle installs it, then it downloads a delta of what changed (the app and the world's scripts, not the unchanged Poly Haven pack) rather than the whole app, falling back to the full archive otherwise. no coverage: only a published release exercises it (observed)

## Platform notes

Status: observed

- **Mac:** Settings is the Settings window (⌘,); Connections and Library are sidebar items instead of rows here; Updates is Mac-only (Sparkle).
- **iPhone:** Settings is a tab and reaches Connections and the library. Health's switch is iPhone-only: HealthKit holds no data on the Mac. (observed)
- **Mock:** `-ZephyrMock` offers the switch on both platforms, reading a fixture watch whose HRV dips over the last four mornings, so the Mac can drive it headlessly; `-ZephyrHealth YES` starts it on. (observed)
- **Web:** no Health reading (a read-only line about the iPhone's Health), calendar, trainer, Zephyr Ride, trainer defaults, Claude or Updates sections; appearance is kept per browser; onboarding builds the plan on the backend. See [Zephyr for web](web-app.md). (proposed) The training area for weather is a place searched by name or Use my location, kept to about 10 km. (observed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| iPad | Matches | As the iPhone; Settings is a sidebar item at regular width (observed) |
| Web | Drift | Settings and onboarding are built without Health reading, calendar, trainer, Zephyr Ride, Claude or Updates; see [Zephyr for web](web-app.md) |

## Open questions

- Strength off says the library still has every strength session, but no client's library lists strength sessions yet, so a rider opted out has no way to start one by hand (the Mac's Start Strength menu item starts only a planned one or Start's offer, which opted out is none). Add a Strength section to the library (Mac, iPhone; the web can show it without a player)?

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/StrengthFields.swift`, `app/Zephyr/Zephyr/Views/SettingsView.swift`, `app/Zephyr/Zephyr/Views/HealthSettingsSection.swift`, `app/Zephyr/Zephyr/Views/CalendarSettingsSection.swift`, `app/Zephyr/Zephyr/Views/OnboardingView.swift`, `app/Zephyr/Zephyr/Views/OnboardingConnectStep.swift`, `app/Zephyr/Zephyr/Views/OnboardingPrivacyStep.swift`, `app/Zephyr/Zephyr/Updates/AppUpdater.swift`, `app/Zephyr/Zephyr/Components/TrainerFeelViews.swift`, `app/Zephyr/Zephyr/Views/SensorSettingsView.swift`
- iPhone: `app/Zephyr/Zephyr/Components/StrengthFields.swift`, `app/Zephyr/Zephyr/Views/SettingsView.swift`, `app/Zephyr/Zephyr/Views/HealthSettingsSection.swift`, `app/Zephyr/Zephyr/Views/CalendarSettingsSection.swift`, `app/Zephyr/Zephyr/Domain/HealthStore.swift`, `app/Zephyr/Zephyr/Domain/HealthKitSource.swift`, `app/Zephyr/Zephyr/Views/OnboardingView.swift`, `app/Zephyr/Zephyr/Views/OnboardingConnectStep.swift`, `app/Zephyr/Zephyr/Views/OnboardingPrivacyStep.swift`, `app/Zephyr/Zephyr/Views/SensorSettingsView.swift`
- Web: `web/src/app/screens/Settings.tsx`, `web/src/app/screens/Onboarding.tsx`, `web/src/app/ui/fields.tsx`
