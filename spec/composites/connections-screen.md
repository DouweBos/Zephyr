# Connections screen

Strava, Garmin, Zwift and intervals.icu: connecting each through Zephyr's server (OAuth in the browser), importing rides, sending the next seven days of workouts (and the changed ones after every replan), uploading finished rides to Strava and intervals.icu and, when the rider opts in, keeping the plan on its calendar; on the Mac, the Zwift workouts folder too.

**Level:** composite<br>
**Leads:** both<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. When signed out: a banner asking to sign in, since tokens live on the server.
2. A [Provider card](../components/provider-card.md) per service: icon, name, status ("Connected as Sam Rider"), Connect or Disconnect, what it does, capability chips, when workouts were last sent; for intervals.icu, connected, the "Keep my plan on the intervals.icu calendar" toggle.
3. Mac: the Zwift workouts folder card with its path, file count and Sync now; when Zwift holds several profile folders (one per Zwift account that rode on the Mac), a "Your Zwift profile" picker, warning "Pick yours" until the rider does. The choice is the rider's. (confirmed by the maintainer, 2026-12-29)
4. Import rides, Import a ride file and Send the next 7 days, with the last import time; with a destination connected that takes workouts one by one, the "Send changed workouts after a replan" toggle (the account's, on by default).

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Not connected | "Not connected", Connect (prominent) |
| Connecting | Spinner in place of the button |
| Connected | "Connected as …" in green, Disconnect |
| Needs attention / unavailable | The reason in warning / danger color |
| Importing | "Importing", button disabled |
| intervals.icu just connected | "Upload your last 90 days to intervals.icu?" saying Zephyr's rides from then go up once so its fitness chart starts with them, that later rides go up anyway, and that it asks only once; Upload rides and Not now (confirmed by the maintainer, 2026-12-29) |
| Uploading past rides | A spinner beside the actions, then a toast: "Sent 12 rides from the last 90 days to intervals.icu." (confirmed by the maintainer, 2026-12-29) |
| intervals.icu connected, plan off | Toggle off (the default once connected; confirmed by the maintainer, 2026-12-29); rides still upload |
| intervals.icu connected, plan on | Toggle on; "The next 7 days, kept up to date as your plan changes. Updated …" |
| Zwift folder missing (Mac) | "Zwift isn't installed" |
| Zwift folder synced (Mac) | "5 workouts in …/Zwift/Workouts/123456, 2 minutes ago" |
| Several Zwift profiles, none picked (Mac) | The picker on "Pick yours" and a warning line; workouts go to the first profile meanwhile (confirmed by the maintainer, 2026-12-29) |

## Rules

Status: observed

- [Mac] [iPhone] Given a service, when the user connects it and approves, then it shows as connected and an import runs. test `ConnectionsTests.swift#callbackConnectsTheProvider`
- [Mac] Given Zwift installed, when the plan changes or the user taps Sync now, then the backend builds the next seven days' indoor sessions as .zwo files and the Mac writes them in Zwift's folder, replacing only Zephyr's own files. test `ConnectionsTests.swift#zwiftFolderGetsTheIndoorWeek`
- [Mac] Given several Zwift profiles, when each rider picks theirs, then the plan's files and saved workouts go to that rider's folder. test `ConnectionsTests.swift#eachRidersWorkoutsGoIntoTheirOwnZwiftProfileFolder`
- [Mac] [iPhone] Given rides arriving from two services, when they're the same ride, then it's kept once. test `TodayTests.swift#importAddsNewRidesOnce`
- [Mac] [iPhone] Given each state, when the screen shows, then the card matches the table. preview `Connections`
- [Mac] [iPhone] Given intervals.icu connected, when a ride finished in Zephyr uploads its FIT with the next sync, then the server passes it on to intervals.icu; if intervals.icu can't take it yet the file stays waiting on the device and goes again with the next sync, and a file intervals.icu refuses for good isn't retried. test `FITUploadTests.swift#aWaitingFITSurvivesARelaunchAndARetry`
- [Mac] [iPhone] [Web] Given intervals.icu connected with the plan toggle off, when the user sends the next 7 days, then nothing goes to intervals.icu. test `IntervalsConnectionTests.swift#thePlanGoesOnTheCalendarOnlyWhenTheRiderOptsIn`, test `connections.test.tsx#is off until a service that takes workouts is connected`
- [Mac] [iPhone] [Web] Given the plan toggle on, when the plan changes on any client (a re-plan, a swap, a new day) or the user sends the next 7 days, then the backend keeps the intervals.icu calendar holding exactly the planned rides from today through the sixth day after, in Zephyr's watts: changed ones updated in place, dropped ones removed, the rider's own entries untouched; a week that hasn't changed isn't sent again. test `IntervalsConnectionTests.swift#theCalendarFollowsAReplanFromAnyClient`, test `delivery.test.ts#keeps the calendar toggle on the account, and puts the week on it again after any client's replan` (observed)
- [Mac] [iPhone] [Web] Given the plan toggle, when it's set on any device, then it's the account's, the same on every device. test `IntervalsConnectionTests.swift#theOptInIsTheAccountsOnEveryDevice`, test `connections.test.tsx#shows the calendar on when another device turned it on` (observed)
- [Mac] [iPhone] Given intervals.icu connected, when rides import, then rides other devices sent it come in as summaries; Strava-sourced ones (intervals.icu doesn't share them) and Zephyr's own uploads are skipped, and a ride already here from another service is kept once. test `TodayTests.swift#importAddsNewRidesOnce`
- [Mac] [iPhone] [Web] Given connected workout destinations, when the plan is replanned by any client, then the backend sends them the changed workouts. test `AutoSendTests.swift#aReplanSendsTheChangedWorkoutsToConnectedDestinations`, test `delivery.test.ts#after a replan sends each connected destination only the rides it changed, unless auto-send is off` (confirmed by the maintainer, 2026-12-29; server-side observed)
- [Mac] [iPhone] [Web] Given "Send changed workouts after a replan", when it's turned off on any device, then the account's replans send nothing on their own; it starts on. test `AutoSendTests.swift#autoSendIsTheAccountsSettingAndOffSendsNothing`, test `connections.test.tsx#is the account's setting, shown once a destination is connected, and turned off on the backend` (observed)
- [Mac] [iPhone] Given automatic sending, when a destination isn't connected or is a calendar, then it gets nothing: intervals.icu's calendar follows only its own toggle. test `AutoSendTests.swift#disconnectedDestinationsAndCalendarsAreLeftToTheirOwnRules` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] [Web] Given a service disconnected, when it's connected again, then its toggle and what it was sent are forgotten. test `delivery.test.ts#forgets a destination's toggle and what it was sent when it's disconnected` (observed)
- [Mac] [iPhone] Given intervals.icu just connected, when the connection completes, then "Keep my plan on the intervals.icu calendar" is off until the rider turns it on. test `IntervalsConnectionTests.swift#keepMyPlanStartsOffOnceConnected` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] [Web] Given intervals.icu connected for the first time by this account, when the connection completes, then Zephyr offers once to upload the last 90 days of rides recorded in Zephyr; Upload rides sends them from the server's stored FIT files, skipping any intervals.icu already has, and Not now sends nothing; the account isn't offered again on any device. test `IntervalsConnectionTests.swift#connectingOffersTheLast90DaysOfRidesOnce`, test `IntervalsConnectionTests.swift#notNowSendsNothing`, test `uploads.test.ts#uploads the last 90 days of stored rides to intervals.icu` (confirmed by the maintainer, 2026-12-29; once per account observed)
- [Mac] [iPhone] Given Strava connected, when a ride finished in Zephyr uploads its FIT with the next sync, then the server passes it on to Strava too; a ride one service took isn't sent to it again when another fails and the file retries, and a Strava connection made before Zephyr asked for upload access refuses it until reconnected. test `uploads.test.ts#uploads a finished ride's FIT to a connected Strava`, test `uploads.test.ts#passes over a token without write access for good`, test `uploads.test.ts#never sends a ride twice to a provider that took it` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] [Web] Given a ride file (.fit, .gpx, .tcx), when it's imported, then the backend reads it into the history, replans, and sends it on to each connected service that takes rides, keeping a FIT for later backfills. test `ConnectionsTests.swift#aRideFileIsImportedAndSentOnToTheConnectedServices`, test `rideImport.test.ts#forwards an imported ride to each connected provider that takes rides, and keeps a FIT for later backfills`, test `connections.test.tsx#imports a ride file through the backend, then the replan banner; a refused file says why` (observed)

## Interactions

Status: observed

- [Mac] [iPhone] Given a connected service, when the user taps Disconnect, then the server forgets its tokens and the card shows Not connected. test `ConnectionsTests.swift#disconnectDropsTheConnection`
- [Mac] [iPhone] [Web] Given connected services, when the user taps Send the next 7 days, then the backend sends Garmin every ride and Zwift the indoor ones, in watts, and syncs a calendar the rider turned on. test `PlanTests.swift#sendWorkoutsReachesGarminWithTheComingWeek`, test `connections.test.tsx#asks the backend to build and send the coming week, and says what each service took`
- [Mac] [iPhone] [Web] Given intervals.icu connected, when the user turns the plan toggle on, then the coming week goes on its calendar and a toast says how many; turned off, Zephyr's workouts come back off it. test `IntervalsConnectionTests.swift#turningItOffTakesZephyrsWorkoutsBackOff`, test `connections.test.tsx#puts the coming week on the calendar when turned on, leaves keeping it in step to the backend, and takes it off`
- [Mac] [iPhone] Given a planned ride, when the user shares it as .zwo, then the backend builds the file at the rider's FTP. test `ConnectionsTests.swift#zwoShareFileIsBuiltByTheBackend` (observed)

## Platform notes

Status: observed

- **Mac:** the Zwift folder card; Zwift reads `~/Documents/Zwift/Workouts/<id>/`, one numbered folder per Zwift account; with none yet, Zephyr writes to a `Zephyr` folder there. Picking another profile clears Zephyr's files from the old one.
- **iPhone:** no folder; rides are shared as .zwo from the session detail, the file built by the backend.
- **Web:** no Zwift workouts folder; OAuth returns to `/app/connections`; Import a ride file (.fit, .gpx, .tcx) picked or dropped. See [Zephyr for web](web-app.md). (observed)
- **All:** the backend builds, sends and keeps everything here; the apps only show it. The Mac writes the .zwo files it answers into Zwift's folder; offline the folder keeps what it has. (observed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | Garmin gets no ride FIT: its partner API has no upload (decided 2026-12-29) |
| iPhone | Leads | Reached from Settings |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Leads | Built on the backend like the apps; no Zwift folder |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/ConnectionsView.swift`, `app/Zephyr/Zephyr/Domain/ConnectionsStore.swift`
- iPhone: `app/Zephyr/Zephyr/Views/ConnectionsView.swift`, `app/Zephyr/Zephyr/Domain/ConnectionsStore.swift`
- Web: `web/src/app/screens/Connections.tsx`, `web/src/app/stores/connections.ts`, `backend/src/providers/delivery.ts`
