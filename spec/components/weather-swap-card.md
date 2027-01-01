# Weather swap card

An outdoor session the forecast rules out, with one-tap alternatives that keep the week's load: ride it indoors, a strength session of similar load, or the next drier day that fits.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Today screen](../composites/today-screen.md)

## Anatomy

Status: observed

1. The issue's symbol (rain, wind, cold, heat) in the warning color, then "Saturday: Long Ride" and the issues ("76% chance of rain · Wind 39 km/h").
2. Up to three option rows, in order: Ride indoors (only with a smart trainer), Strength instead (with its load), Move to a drier day (only when one fits the availability). The issues, the order and each option come from Today's answer; the app judges no forecast (observed).

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Smart trainer | Ride indoors first |
| No smart trainer | Strength first |
| A drier day this week fits | Move row naming the day and top temperature |
| No drier day fits | No move row |

## Rules

Status: observed

- [Mac] [iPhone] Given a ruled-out session, when the card shows, then the options appear indoor, strength, move, as the backend offers them. test `weather.test.ts`, test `TodayTests.swift#weatherSwapAppliesAndUndoes`
- [Mac] [iPhone] Given an option, when VoiceOver focuses it, then it reads the option and its detail. preview `Weather swap card`

### Decided

- Swaps are never applied automatically overnight: the rider always picks. (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given an option, when the user taps it, then the swap applies at once and a toast says it can be undone from the session. test `TodayTests.swift#weatherSwapAppliesAndUndoes`

## Platform notes

Status: observed

- **iPhone:** a light haptic confirms the tap.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](../composites/ipad.md)); checked on the simulator (observed) |
| Web | Missing | Not built; see [Zephyr for web](../composites/web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/WeatherSwapCard.swift`
- iPhone: `app/Zephyr/Zephyr/Components/WeatherSwapCard.swift`
