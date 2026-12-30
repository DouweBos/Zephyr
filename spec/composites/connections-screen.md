# Connections screen

Strava, Garmin, Zwift and intervals.icu: connecting each through Zephyr's server (OAuth in the browser), importing rides, sending the next seven days of workouts (and the changed ones after every replan), uploading finished rides to Strava and intervals.icu and, when the rider opts in, keeping the plan on its calendar; on the Mac, the Zwift workouts folder too.

**Level:** composite<br>
**Leads:** both<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. When signed out: a banner asking to sign in, since tokens live on the server.
2. A [Provider card](../components/provider-card.md) per service: icon, name, status ("Connected as Sam Rider"), Connect or Disconnect, what it does, capability chips, when workouts were last sent; for intervals.icu, connected, the "Keep my plan on the intervals.icu calendar" toggle.
3. Mac: the Zwift workouts folder card with its path, file count and Sync now; when Zwift holds several profile folders (one per Zwift account that rode on the Mac), a "Your Zwift profile" picker, warning "Pick yours" until the rider does. The choice is the rider's. (confirmed by Douwe, 2026-12-29)
4. Import rides and Send the next 7 days, with the last import time.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Not connected | "Not connected", Connect (prominent) |
| Connecting | Spinner in place of the button |
| Connected | "Connected as …" in green, Disconnect |
| Needs attention / unavailable | The reason in warning / danger color |
| Importing | "Importing", button disabled |
| intervals.icu just connected | "Upload your last 90 days to intervals.icu?" saying Zephyr's rides from then go up once so its fitness chart starts with them, that later rides go up anyway, and that it asks only once; Upload rides and Not now (confirmed by Douwe, 2026-12-29) |
| Uploading past rides | A spinner beside the actions, then a toast: "Sent 12 rides from the last 90 days to intervals.icu." (confirmed by Douwe, 2026-12-29) |
| intervals.icu connected, plan off | Toggle off (the default once connected; confirmed by Douwe, 2026-12-29); rides still upload |
| intervals.icu connected, plan on | Toggle on; "The next 7 days, kept up to date as your plan changes. Updated …" |
| Zwift folder missing (Mac) | "Zwift isn't installed" |
| Zwift folder synced (Mac) | "5 workouts in …/Zwift/Workouts/123456, 2 minutes ago" |
| Several Zwift profiles, none picked (Mac) | The picker on "Pick yours" and a warning line; workouts go to the first profile meanwhile (confirmed by Douwe, 2026-12-29) |

## Rules

Status: observed

- [Mac] [iPhone] Given a service, when the user connects it and approves, then it shows as connected and an import runs. test `ConnectionsTests.swift#callbackConnectsTheProvider`
- [Mac] Given Zwift installed, when the plan changes or the user taps Sync now, then the next seven days' indoor sessions are .zwo files in Zwift's folder, and only Zephyr's own files are replaced. test `ConnectionsTests.swift#zwiftFolderGetsTheIndoorWeek`
- [Mac] [iPhone] Given rides arriving from two services, when they're the same ride, then it's kept once. test `TodayTests.swift#importAddsNewRidesOnce`
- [Mac] [iPhone] Given each state, when the screen shows, then the card matches the table. preview `Connections`
- [Mac] [iPhone] Given intervals.icu connected, when a ride finished in Zephyr uploads its FIT with the next sync, then the server passes it on to intervals.icu; if intervals.icu can't take it yet the file stays waiting on the device and goes again with the next sync, and a file intervals.icu refuses for good isn't retried. test `FITUploadTests.swift#aWaitingFITSurvivesARelaunchAndARetry`
- [Mac] [iPhone] Given intervals.icu connected with the plan toggle off, when the user taps Send the next 7 days, then nothing goes to intervals.icu. test `IntervalsConnectionTests.swift#thePlanGoesOnTheCalendarOnlyWhenTheRiderOptsIn`
- [Mac] [iPhone] Given the plan toggle on, when the plan changes (a re-plan, a swap, a sync) or the user taps Send the next 7 days, then the intervals.icu calendar holds exactly the planned rides from today through the sixth day after, in Zephyr's watts: changed ones updated in place, dropped ones removed, the rider's own entries untouched; a week that hasn't changed isn't sent again. test `IntervalsConnectionTests.swift#anUnchangedWeekIsNotSentAgain`
- [Mac] [iPhone] Given the plan toggle, when it's set, then it's kept for this rider only. test `IntervalsConnectionTests.swift#theOptInIsKeptPerRider`
- [Mac] [iPhone] Given intervals.icu connected, when rides import, then rides other devices sent it come in as summaries; Strava-sourced ones (intervals.icu doesn't share them) and Zephyr's own uploads are skipped, and a ride already here from another service is kept once. test `TodayTests.swift#importAddsNewRidesOnce`
- [Mac] [iPhone] Given connected workout destinations, when the plan is replanned, then the changed workouts are sent to them automatically. test `AutoSendTests.swift#aReplanSendsTheChangedWorkoutsToConnectedDestinations`, test `DeliveryLedgerTests.swift#aReplanSendsOnlyWhatItChanged`, test `AutoSendTests.swift#theLedgerIsTheRidersAndSurvivesARelaunch` (confirmed by Douwe, 2026-12-29)
- [Mac] [iPhone] Given automatic sending, when a destination isn't connected or is a calendar, then it gets nothing: intervals.icu's calendar follows only its own toggle. test `AutoSendTests.swift#disconnectedDestinationsAndCalendarsAreLeftToTheirOwnRules` (confirmed by Douwe, 2026-12-29)
- [Mac] [iPhone] Given intervals.icu just connected, when the connection completes, then "Keep my plan on the intervals.icu calendar" is off until the rider turns it on. test `IntervalsConnectionTests.swift#keepMyPlanStartsOffOnceConnected` (confirmed by Douwe, 2026-12-29)
- [Mac] [iPhone] Given intervals.icu connected for the first time by this rider, when the connection completes, then Zephyr offers once to upload the last 90 days of rides recorded in Zephyr; Upload rides sends them from the server's stored FIT files, skipping any intervals.icu already has, and Not now sends nothing; it isn't offered again. test `IntervalsConnectionTests.swift#connectingOffersTheLast90DaysOfRidesOnce`, test `IntervalsConnectionTests.swift#notNowSendsNothing`, test `uploads.test.ts#uploads the last 90 days of stored rides to intervals.icu` (confirmed by Douwe, 2026-12-29)
- [Mac] [iPhone] Given Strava connected, when a ride finished in Zephyr uploads its FIT with the next sync, then the server passes it on to Strava too; a ride one service took isn't sent to it again when another fails and the file retries, and a Strava connection made before Zephyr asked for upload access refuses it until reconnected. test `uploads.test.ts#uploads a finished ride's FIT to a connected Strava`, test `uploads.test.ts#passes over a token without write access for good`, test `uploads.test.ts#never sends a ride twice to a provider that took it` (confirmed by Douwe, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given a connected service, when the user taps Disconnect, then the server forgets its tokens and the card shows Not connected. test `ConnectionsTests.swift#disconnectDropsTheConnection`
- [Mac] [iPhone] Given connected services, when the user taps Send the next 7 days, then Garmin gets every ride and Zwift the indoor ones, in watts. test `PlanTests.swift#sendWorkoutsReachesGarminWithTheComingWeek`
- [Mac] [iPhone] Given intervals.icu connected, when the user turns the plan toggle on, then the coming week goes on its calendar and a toast says how many; turned off, Zephyr's workouts come back off it. test `IntervalsConnectionTests.swift#turningItOffTakesZephyrsWorkoutsBackOff`
- [Web] Given connected services, when the rider clicks Send the next 7 days, then the backend sends Garmin every ride and Zwift the indoor ones, in watts, and syncs a calendar the rider turned on. test `connections.test.tsx#asks the backend to build and send the coming week, and says what each service took` (observed)
- [Web] Given intervals.icu connected, when the rider turns the plan toggle on, then the coming week goes on its calendar and a toast says how many; turned off, Zephyr's workouts come back off it. test `connections.test.tsx#puts the coming week on the calendar when turned on, keeps it in step after a plan change here, and takes it off` (observed)

## Platform notes

Status: observed

- **Mac:** the Zwift folder card; Zwift reads `~/Documents/Zwift/Workouts/<id>/`, one numbered folder per Zwift account; with none yet, Zephyr writes to a `Zephyr` folder there. Picking another profile clears Zephyr's files from the old one.
- **iPhone:** no folder; rides are shared as .zwo from the session detail.
- **Web:** no Zwift workouts folder; OAuth returns to `/app/connections`; the backend builds the workouts it sends and syncs to the calendar; Import a ride file (.fit, .gpx, .tcx, picked or dropped) besides Import rides. See [Zephyr for web](web-app.md). (observed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | Garmin gets no ride FIT: its partner API has no upload (decided 2026-12-29) |
| iPhone | Leads | Reached from Settings |
| Web | Drift | Built on the backend; the calendar toggle and past-rides offer are per browser, and changed workouts aren't sent on their own after a replan; see [Zephyr for web](web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/ConnectionsView.swift`, `app/Zephyr/Zephyr/Domain/ConnectionsStore.swift`
- iPhone: `app/Zephyr/Zephyr/Views/ConnectionsView.swift`, `app/Zephyr/Zephyr/Domain/ConnectionsStore.swift`
- Web: `web/src/app/screens/Connections.tsx`, `web/src/app/stores/connections.ts`, `backend/src/providers/delivery.ts`
