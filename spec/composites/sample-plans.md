# Sample plans

What a Zephyr plan looks like for each focus: one four-week cycle for a template rider, browsable without an account, with a way to start it, and kept for signed-in riders to compare focuses before switching.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Library screen](library-screen.md), [Account sign-in](account-sign-in.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. A card per focus, the two on-ramps first (Get started, Get back into it), then All-round, Climbing, Sprint, Endurance: its symbol, name and summary.
2. Focus detail: an hours-a-week picker (5, 8, 12 hours), then one section per week of the cycle: its phase ("Base week 1 of 4"), target load, and a row per session with weekday, name, duration and load, coloured by category.
3. Toolbar: Start this plan, or Switch to this plan for a rider who has one.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Catalog loading | "Loading workouts" with a spinner |
| Catalog unavailable | "Workouts need a connection the first time" and Try again |
| Ready | The six focus cards; a focus shows its cycle |
| Planning a focus | "Planning" with a spinner while the backend plans the cycle |
| Offline | "Needs a connection": the backend plans samples, so none show without it |
| Hours changed | The backend plans the cycle again for the new hours |

## Rules

Status: observed

- [Mac] [iPhone] Given a focus and weekly hours, when the sample shows, then it's one base-to-recovery cycle with quality sessions and strength, planned by the backend (`GET /api/sample-plans`, no account needed). test `planning.test.ts#samplePlanIsOneCycleForATemplateRider`
- [Mac] [iPhone] Given signed out, when the sample plans show, then every focus is browsable. preview `Sample plans`
- [Mac] [iPhone] Given signed in, when the shell shows, then Sample plans stays reachable. test `AccessTests.swift#signedInRidersKeepSamplePlans`

## Interactions

Status: observed

- [Mac] [iPhone] Given a ride in the sample, when the user taps it, then its workout detail opens, read only when signed out. preview `Sample plan`
- [Mac] [iPhone] Given a sample, when the user taps Start this plan while signed out, then sign-in opens, and once signed in onboarding starts with that focus and hours chosen. test `AccessTests.swift#startingASamplePlanSignsInThenSeedsOnboarding`
- [Mac] [iPhone] Given a rider with a plan, when they tap Switch to this plan, then onboarding opens with that focus and hours and the rest of their profile kept. test `AccessTests.swift#signedInRidersKeepSamplePlans`

## Platform notes

Status: observed

- **iPhone:** a tab while signed out; signed in, a row under Settings › Services, beside the workout library.
- **Mac:** a sidebar item, signed in or out; signed in it sits after Library.
- **Web:** the signed-out landing screen, as on iPhone; starting from a plan signs in, then onboards. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Missing | Not built; see [Zephyr for web](web-app.md) |

## Open questions

- None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/SamplePlansView.swift`
- iPhone: `app/Zephyr/Zephyr/Views/SamplePlansView.swift`
- Engine: `engine/src/planning/generator.ts`, `engine/test/planning.test.ts`
