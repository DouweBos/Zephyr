# Today screen

The first tab: what to ride today, what the forecast means for the next days, current form and the week's progress.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Session card](../components/session-card.md), [Weather swap card](../components/weather-swap-card.md), [Form card](../components/form-card.md), [Week progress card](../components/week-progress-card.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. Date, then the phase and week in the cycle ("Base week 2 of 4") with the phase's one-line summary.
2. A banner listing what the last re-plan changed, when it changed something.
3. Today's sessions, each a card with its start button; or a rest-day card.
4. Weather: a swap card per outdoor session in the next four days that the forecast rules out.
5. Form card.
6. Week progress card.
7. Coming up: the next four planned sessions.
8. "Feeling tired? Ease the next days" button.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Session planned today | Its card with Start ride, Start strength, or Ride outside / Ride indoors for an outdoor ride |
| Rest day | "Rest day" with a Ride anyway button |
| Session done | Its card with a green check and no start button |
| Forecast rules out an outdoor ride | A weather swap card in the Weather section |
| Forecast fine or unknown | No Weather section |
| A re-plan changed sessions | A positive banner listing the changes, dismissible |

## Rules

Status: observed

- [Mac] [iPhone] Given a planned session today, when Today shows, then its card and a start button that fits the session show at the top. preview `Today`
- [Mac] [iPhone] Given rain or wind over the rider's limits during an outdoor session in the next four days, when Today shows, then a weather swap card offers alternatives. test `TodayTests.swift#weatherSwapAppliesAndUndoes`
- [Mac] [iPhone] Given the mock rider, when Today shows, then the week, form and coming-up sections are filled from four months of history. test `TodayTests.swift#mockRiderHasAPlanAndHistory`

## Interactions

Status: observed

- [Mac] [iPhone] Given a session card, when the user taps it, then the session detail opens (zooming out of the card on iPhone). preview `Today`
- [Mac] [iPhone] Given the tired button, when the user taps it, then the next days get easier and a toast confirms. test `TodayTests.swift#tiredReplanReportsChangesOrKeepsAnEasyWeek`
- [Mac] [iPhone] Given connected services, when the user taps Import rides (or pulls to refresh on iPhone), then new rides arrive once, without duplicates. test `TodayTests.swift#importAddsNewRidesOnce`
- [Mac] [iPhone] Given `-ZephyrOpenSession today`, when the app launches, then today's first session opens. test `TodayTests.swift#openSessionLaunchFlagPicksToday`

## Platform notes

Status: observed

- **iPhone:** pull to refresh syncs and sends workouts; haptics confirm swaps.
- **Mac:** content is centered at 720 pt wide in the detail column.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad     | Unverified |       |

## Open questions

- Should a done session show the ride's numbers on Today, or only in detail? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/TodayView.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Views/TodayView.swift`
