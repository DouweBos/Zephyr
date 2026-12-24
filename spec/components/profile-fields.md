# Profile fields

The rider's settings as form sections and pickers, shared by Settings and onboarding: training, available time, the rider, weather limits, and the focus picker.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Settings and onboarding](../composites/settings-onboarding.md)

## Anatomy

Status: observed

- Training: focus, hours per week, strength sessions per week (0–2), strength equipment, smart trainer.
- Available time: a stepper per weekday in 15-minute steps; 0 reads "Rest".
- You: weight, Set FTP by hand (then FTP), Plan fitness tests, max and resting heart rate; the footer gives the estimate and says tests come every other cycle.
- Weather swaps: rain chance, wind, colder than, hotter than.
- Focus picker: a selectable row per focus with its summary.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| FTP estimated | No FTP row; footer "FTP is estimated from your rides: 262 W." |
| FTP set by hand | FTP stepper; footer names the estimate it overrides |
| Day with no time | "Rest" |

## Rules

Status: observed

- [Mac] [iPhone] Given the sections, when they show, then every value has a labelled control. preview `Profile fields`
- [Mac] [iPhone] Given the focus picker, when a focus is chosen, then it's checked and tinted. preview `Focus picker`

## Interactions

Status: observed

- [Mac] [iPhone] Given Set FTP by hand, when the user turns it on, then FTP starts at the estimate. preview `Profile fields`
- [Mac] [iPhone] Given Plan fitness tests (on by default), when the user turns it off, then the plan schedules no tests from the next re-plan. test `PlanningVarietyTests.swift#testsAreScheduledAndCanBeTurnedOff`

## Platform notes

Status: observed

None.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad     | Unverified |       |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/ProfileFields.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Components/ProfileFields.swift`
