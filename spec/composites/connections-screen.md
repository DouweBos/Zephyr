# Connections screen

Strava, Garmin and Zwift: connecting each through Zephyr's server (OAuth in the browser), importing rides, and sending the next seven days of workouts; on the Mac, the Zwift workouts folder too.

**Level:** composite<br>
**Leads:** both<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. When signed out: a banner asking to sign in, since tokens live on the server.
2. A card per service: icon, name, status ("Connected as Sam Rider"), Connect or Disconnect, what it does, capability chips, when workouts were last sent.
3. Mac: the Zwift workouts folder card with its path, file count and Sync now.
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
| Zwift folder missing (Mac) | "Zwift isn't installed" |
| Zwift folder synced (Mac) | "5 workouts in …/Zwift/Workouts/123456, 2 minutes ago" |

## Rules

Status: observed

- [Mac] [iPhone] Given a service, when the user connects it and approves, then it shows as connected and an import runs. test `ConnectionsTests.swift#callbackConnectsTheProvider`
- [Mac] Given Zwift installed, when the plan changes or the user taps Sync now, then the next seven days' indoor sessions are .zwo files in Zwift's folder, and only Zephyr's own files are replaced. test `ConnectionsTests.swift#zwiftFolderGetsTheIndoorWeek`
- [Mac] [iPhone] Given rides arriving from two services, when they're the same ride, then it's kept once. test `TodayTests.swift#importAddsNewRidesOnce`
- [Mac] [iPhone] Given each state, when the screen shows, then the card matches the table. preview `Connections`

## Interactions

Status: observed

- [Mac] [iPhone] Given a connected service, when the user taps Disconnect, then the server forgets its tokens and the card shows Not connected. test `ConnectionsTests.swift#disconnectDropsTheConnection`
- [Mac] [iPhone] Given connected services, when the user taps Send the next 7 days, then Garmin gets every ride and Zwift the indoor ones, in watts. test `PlanTests.swift#sendWorkoutsReachesGarminWithTheComingWeek`

## Platform notes

Status: observed

- **Mac:** the Zwift folder card; Zwift reads `~/Documents/Zwift/Workouts/<id>/`.
- **iPhone:** no folder; rides are shared as .zwo from the session detail.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      | Reached from Settings |
| iPad     | Unverified |       |

## Open questions

- Should sending workouts run automatically after every re-plan? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/ConnectionsView.swift`, `app/Zephyr/Zephyr/Domain/ConnectionsStore.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Views/ConnectionsView.swift`, `app/Zephyr/Zephyr/Domain/ConnectionsStore.swift`
