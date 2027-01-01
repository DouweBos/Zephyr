# Today screen

The first tab: how ready the rider is, what to ride today, what the forecast means for the next days, where they are in the block, form, the week, and what's been done.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Ride events](ride-events.md), [Readiness card](../components/readiness-card.md), [Session card](../components/session-card.md), [Weather swap card](../components/weather-swap-card.md), [Block progress card](../components/block-progress-card.md), [Week progress card](../components/week-progress-card.md), [Form card](../components/form-card.md), [Activity list](../components/activity-list.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. Date, then the phase and week in the cycle ("Base week 2 of 4") with the phase's one-line summary, which leaves strength out for a rider opted out of it (observed; test `SettingsTests.swift#strengthIsOnOffThenHowManyAndWhere`).
2. A banner listing what the last re-plan changed, when it changed something.
3. Readiness card, with the morning check-in and Can't train ([Readiness card](../components/readiness-card.md)).
4. Today's workout: with nudges active, one line first naming them and until when ("More threshold and sweet spot, harder VO2max, until Jan 18"), opening [Shape your training](shape-training.md); each session a card with its start button and, for a planned ride, "Another workout like this"; or a rest-day card.
5. Zephyr Ride events: the plan's offers (today's session as a group workout, stand-ins) or the next two starts; the Mac opens one, the iPhone shows them read-only ([Ride events](ride-events.md); observed).
6. Weather: a swap card per outdoor session in the next four days that the forecast rules out, headed with the training area's name; the backend judges the forecast for the area and offers the options, the app only shows them (observed).
7. Block progress card.
8. Week progress card, with the rider's rest days marked.
9. Form card.
10. Level card, opening Achievements ([Achievements and levels](achievements.md); observed).
11. Coming up: the next four planned sessions.
12. Recent activities: the last three, and All activities.
13. "Feeling tired? Ease the next days" button.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Session planned today | Its card with Start ride, Start strength, or Ride outside / Ride indoors for an outdoor ride |
| Rest day | "Rest day" with a Ride anyway button: on the Mac it opens Zephyr Ride's routes, elsewhere an easy indoor ride (observed) |
| Session done | Its card with a green check, the ride's numbers (time, load, NP, distance, heart rate) and no start button |
| Forecast rules out an outdoor ride | A weather swap card in the Weather section |
| Forecast fine or unknown | No Weather section |
| A re-plan changed sessions | A positive banner listing the changes, dismissible |
| Readiness low and a quality session today | A caution banner under the session naming the day it would move to ("Readiness is low today. Move VO2max 5×4 to Thursday and spin easy today?") with Move it, or with Make it easier when no day has room |
| "Great" check-in, readiness ready, an easy endurance ride today | A positive banner under it: "Feeling great and ready: make today's ride 15 minutes longer?" with Make it longer, dismissible for the day |
| Nudges active | Their one line above today's sessions |
| Sick, injured or travelling | Today's sessions skipped, noted "Paused while you're sick" |
| Fitness test today | No "Another workout like this" |
| Offline | The cached day: sessions, weather swaps and advice as the backend last answered; riding and check-ins work and queue; "Needs a connection to change your plan" with Try again at the top, and planner actions (Another workout like this, Move it, Make it longer, weather swaps, Ease the next days, a break) show disabled ([Zephyr backend](backend.md)) (observed) |
| No activities | No Recent activities section |

## Rules

Status: observed

- [Mac] [iPhone] Given the rider's history, when Today shows, then the level card follows the form card and opens Achievements. preview `Today`, preview `Level card` (observed)
- [Mac] [iPhone] Given today's Zephyr Ride events, when Today shows, then their card follows today's workout. preview `Today's events` (observed)
- [Mac] [iPhone] Given a planned session today, when Today shows, then its card and a start button that fits the session show at the top. preview `Today`
- [Mac] [iPhone] Given rain or wind over the rider's limits during an outdoor session in the next four days, when Today shows, then a weather swap card offers alternatives. test `TodayTests.swift#weatherSwapAppliesAndUndoes`, test `TodayTests.swift#weatherIsTheBackendsVerdictOnTheNextFourDays`, test `engine.test.ts#offers weather swaps for a wet weekend from Open-Meteo, and applies the indoor one`
- [Mac] [iPhone] Given the mock rider, when Today shows, then the week, form and coming-up sections are filled from four months of history. test `TodayTests.swift#mockRiderHasAPlanAndHistory`
- [Mac] [iPhone] Given two weeks of history, when Today shows, then readiness, the fitness trend and the block's progress are filled. test `DashboardAppTests.swift#fixtureRiderHasReadinessTrendAndTotals`
- [Mac] [iPhone] Given today's session is done, when Today shows, then its card shows the ride's numbers. test `ScreensTests.swift#aDoneSessionShowsItsRideOnToday`, preview `Completed activity` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given today's session moved to another day (from Plan or by the assistant), when Today shows, then it's no longer today's workout. test `ScreensTests.swift#theAssistantsMoveLeavesTodayToo`, test `ScreensTests.swift#movingASessionGoesThroughThePlannerAndTodayFollows` (observed)

## Interactions

Status: observed

- [Mac] [iPhone] Given a session card, when the user taps it, then the session detail opens (zooming out of the card on iPhone). preview `Today`
- [Mac] [iPhone] Given a planned ride today, when the user taps Another workout like this (or Training › Another Workout Today on the Mac), then it becomes a different workout of the same kind and about the same length, and a toast names it; tapping again moves on to the next. It shows only where the plan answer allows it (never for a fitness test; observed). test `DashboardAppTests.swift#shuffleSwapsTodaysRideForASimilarOne`
- [Mac] [iPhone] Given low readiness and a quality session today, when the user taps Move it (or Make it easier), then the session moves to the day the banner named and today eases, as with the tired button; nothing moves until then. preview `Today` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a great day, when the user taps Make it longer, then today's ride becomes its next length up; dismissed, it isn't offered again that day; nothing changes until then. test `ReadinessBreakTests.swift#theCardAndTodaysLinesRender` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given Recent activities, when the user taps All activities, then every activity shows by month. preview `All activities`
- [Mac] [iPhone] Given the tired button, when the user taps it, then the next days get easier and a toast confirms. test `TodayTests.swift#tiredReplanReportsChangesOrKeepsAnEasyWeek`
- [Mac] [iPhone] Given connected services, when the user taps Import rides (or pulls to refresh on iPhone), then new rides arrive once, without duplicates. test `TodayTests.swift#importAddsNewRidesOnce`
- [Mac] Given a rest day, when the user clicks Ride anyway, then Zephyr Ride opens on its routes, with no workout waiting. test `ZephyrRideFlowTests.swift#aRestDaysRideAnywayOpensZephyrRideWhereTheWorldRenders` (observed)
- [Mac] [iPhone] Given `-ZephyrOpenSession today`, when the app launches, then today's first session opens. test `TodayTests.swift#openSessionLaunchFlagPicksToday`

## Platform notes

Status: observed

- **iPhone:** pull to refresh syncs and sends workouts; haptics confirm swaps.
- **Mac:** content is centered at 720 pt wide in the detail column. A planned ride's button reads "Ride in Zephyr Ride" and opens Zephyr Ride on the route matched to it (Ride indoors does the same for an outdoor ride, so a weather swap indoors lands in the world); the plain ERG ride stays in the session detail. (observed)
- **Web:** no start buttons (the card says to ride it on the Mac or iPhone), no Zephyr Ride events or Ride anyway; Refresh instead of pull to refresh. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Drift | Built on the backend; what differs and what's left is in [Zephyr for web](web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/TodayView.swift`, `app/Zephyr/Zephyr/Components/CompletedActivityCard.swift`, `app/Zephyr/Zephyr/Components/ActiveNudgeLine.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Breaks.swift`
- iPhone: `app/Zephyr/Zephyr/Views/TodayView.swift`, `app/Zephyr/Zephyr/Components/CompletedActivityCard.swift`, `app/Zephyr/Zephyr/Components/ActiveNudgeLine.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Breaks.swift`
