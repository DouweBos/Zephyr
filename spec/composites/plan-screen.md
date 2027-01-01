# Plan screen

The rolling plan: this week and the three after it, day by day, each week with its phase, place in the four-week cycle, load and hours.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Session card](../components/session-card.md), [Library screen](library-screen.md), [Shape your training](shape-training.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. When nudges are set, a banner: "Shaped: " and the nudges in words, with Change, which opens [Shape your training](shape-training.md). (observed)
2. Per week: "This week" or "Week of 4 Jan", phase and "week 2 of 4" in the phase color, planned TSS and hours.
3. A panel with seven day rows: weekday and date, then the day's sessions as compact cards, or "Rest". This week's planned sessions drag onto another day, which highlights as a drop target; their context menu (and VoiceOver actions) has Move to with the days the plan answer allows (the backend lists them with the planner's reason for each one it refuses; observed).
4. A footnote on how the plan rolls.
5. Toolbar: a Plan actions menu (Send workouts, Re-plan from my rides, Ease the next days, Shape your training); on iPhone also Library.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Not onboarded / empty plan | "No plan yet" |
| Today | Its row tinted, date in the accent color |
| Skipped session | Card at half opacity |
| Base / build / recovery week | Phase line in accent / warning / success |
| Nudges set | The Shaped banner above the weeks (observed) |
| Offline | The cached plan with "Needs a connection to change your plan" and Try again at the top; the plan actions menu's re-plan, ease and shape items, Change on the shaped banner, and a session's undo swap, swap and indoor or outdoor show disabled, and sessions can't be dragged or moved ([Zephyr backend](backend.md)) (observed) |

## Rules

Status: observed

- [Mac] [iPhone] Given an onboarded rider, when Plan shows, then this week and three more are listed. test `PlanTests.swift#planReachesThreeWeeksAhead`
- [Mac] [iPhone] Given any week, when it shows, then all seven days are listed, rest days included. preview `Plan`

## Interactions

Status: observed

- [Mac] [iPhone] Given a session, when the user taps it, then its detail opens. preview `Plan`
- [Mac] [iPhone] Given connected Garmin or Zwift, when the user chooses Send workouts, then the next seven days' rides go to Garmin and the indoor ones to Zwift. test `PlanTests.swift#sendWorkoutsReachesGarminWithTheComingWeek`
- [Mac] [iPhone] Given nudges set, when Plan shows, then the Shaped banner names them and Change opens Shape your training. test `ShapeTrainingTests.swift#theControlAndWhatChangedRender` (observed)
- [Mac] [iPhone] Given the Plan actions menu, when the user chooses Shape your training, then it opens as a sheet. preview `Shape your training` (observed)
- [iPhone] Given the iPhone, when the user taps Library, then the library pushes. preview `Plan`
- [Mac] [iPhone] Given a session this week, when the rider drags it to another day, then it moves by the rider's move rules ([Replanning](../engine/replanning.md)), refused next to another quality session or into the past. test `ScreensTests.swift#movingASessionGoesThroughThePlannerAndTodayFollows` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a move refused by the planner, when the session is dropped, then it stays and a toast gives the planner's reason ("That day has gone."). test `ScreensTests.swift#movingASessionGoesThroughThePlannerAndTodayFollows` (observed)

## Platform notes

Status: observed

- **Mac:** Library is its own sidebar item, so Plan has no Library button.
- **Web:** drag with pointer or touch plus Move to in each session's menu; from 1200 px each week is seven columns. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | The weeks and the open session's detail side by side from 900 points wide, one column narrower, as on iPad ([iPad](ipad.md); confirmed by the maintainer, 2027-01-01; details observed) |
| iPhone | Leads | Long-press drag, or Move to from the context menu (observed) |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Missing | Not built; see [Zephyr for web](web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/PlanView.swift`, `app/Zephyr/Zephyr/Views/ShapeTrainingView.swift`
- iPhone: `app/Zephyr/Zephyr/Views/PlanView.swift`, `app/Zephyr/Zephyr/Views/ShapeTrainingView.swift`
