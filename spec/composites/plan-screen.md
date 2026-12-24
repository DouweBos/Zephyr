# Plan screen

The rolling plan: this week and the three after it, day by day, each week with its phase, place in the four-week cycle, load and hours.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Session card](../components/session-card.md), [Library screen](library-screen.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. Per week: "This week" or "Week of 4 Jan", phase and "week 2 of 4" in the phase color, planned TSS and hours.
2. A panel with seven day rows: weekday and date, then the day's sessions as compact cards, or "Rest".
3. A footnote on how the plan rolls.
4. Toolbar: a Plan actions menu (Send workouts, Re-plan from my rides, Ease the next days); on iPhone also Library.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Not onboarded / empty plan | "No plan yet" |
| Today | Its row tinted, date in the accent color |
| Skipped session | Card at half opacity |
| Base / build / recovery week | Phase line in accent / warning / success |

## Rules

Status: observed

- [Mac] [iPhone] Given an onboarded rider, when Plan shows, then this week and three more are listed. test `PlanTests.swift#planReachesThreeWeeksAhead`
- [Mac] [iPhone] Given any week, when it shows, then all seven days are listed, rest days included. preview `Plan`

## Interactions

Status: observed

- [Mac] [iPhone] Given a session, when the user taps it, then its detail opens. preview `Plan`
- [Mac] [iPhone] Given connected Garmin or Zwift, when the user chooses Send workouts, then the next seven days' rides go to Garmin and the indoor ones to Zwift. test `PlanTests.swift#sendWorkoutsReachesGarminWithTheComingWeek`
- [iPhone] Given the iPhone, when the user taps Library, then the library pushes. preview `Plan`

## Platform notes

Status: observed

- **Mac:** Library is its own sidebar item, so Plan has no Library button.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad     | Unverified |       |

## Open questions

- Should sessions be draggable between days? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/PlanView.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Views/PlanView.swift`
