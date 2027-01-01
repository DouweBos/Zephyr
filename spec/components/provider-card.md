# Provider card

One service on the Connections screen: its status, Connect or Disconnect, what it does, and for a service with a calendar (intervals.icu) the rider's opt-in to keep the plan on it.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Connections screen](../composites/connections-screen.md)

## Anatomy

Status: observed

1. The service's symbol in an accent tile, its name, and its status line under it.
2. Connect (prominent), Disconnect (destructive), or a spinner while connecting.
3. What it does, in a sentence.
4. Capability chips ("Imports activities", "Sends workouts", "Uploads rides" on Strava and intervals.icu, "Plan on its calendar", …), stacking when they don't fit across.
5. Connected to a service with a calendar: a toggle "Keep my plan on the intervals.icu calendar" with a line under it.
6. When workouts were last sent, if they were.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Not connected | "Not connected", Connect, no toggle |
| Connecting | Spinner in place of the button |
| Connected | "Connected as …" in green, Disconnect |
| Connected, plan off | Toggle off; "Your rides still upload. Turn it on to see the coming week's workouts there." |
| Connected, plan on | Toggle on; "The next 7 days, kept up to date as your plan changes. Updated 2 minutes ago." |
| Needs attention / unavailable | The reason in warning / danger color |

## Rules

Status: observed

- [Mac] [iPhone] Given each state, when the card shows, then it matches the table. preview `intervals.icu`
- [Mac] [iPhone] Given intervals.icu not connected, connecting, connected with the plan off and on, when the card renders, then it shows that row of the table, in light and dark. test `IntervalsConnectionTests.swift#cardStatesRender`
- [Mac] [iPhone] Given a service without a calendar, or one not connected, when the card shows, then there's no toggle. preview `Connections`

## Interactions

Status: observed

- [Mac] [iPhone] Given the card, when the user taps Connect or Disconnect, then the screen runs it; VoiceOver reads "Connect intervals.icu" or "Disconnect intervals.icu". preview `intervals.icu`

## Platform notes

Status: observed

None.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](../composites/ipad.md)); checked on the simulator (observed) |
| Web | Missing | Not built; see [Zephyr for web](../composites/web-app.md) |

## Open questions

Not applicable yet.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/ProviderCard.swift`
- iPhone: `app/Zephyr/Zephyr/Components/ProviderCard.swift`
