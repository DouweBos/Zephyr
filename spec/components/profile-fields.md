# Profile fields

The rider's settings as form sections and pickers, shared by Settings and onboarding: training, available time, the rider, weather limits, and the focus picker.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Settings and onboarding](../composites/settings-onboarding.md)

## Anatomy

Status: observed

- Training: focus, hours per week, smart trainer.
- Strength (observed): a Strength training switch; while on, Sessions a week as a 1 / 2 segmented control and Where (Gym, Home, Bodyweight), with a footer saying what the choice means and what the chosen place needs (Gym: barbell, machines and cables; Home: dumbbells or a kettlebell; Bodyweight: no equipment). Off is 0 a week; turning it back on restores the count it had, or two.
- Available time: a stepper per weekday in 15-minute steps, each day a row of its own at the form's row height (in onboarding's card, stacked with the usual spacing); 0 reads "Rest". A Training times switch (off by default) adds a time picker beside each day with time, starting at 18:00 on weekdays and 09:00 at the weekend, which [Plan in your calendar](../composites/plan-calendar.md) books as timed blocks. (confirmed by the maintainer, 2026-12-29)
- You: weight, Sex (Not set, Female, Male; optional, picking the rider profile's women's or men's table) (confirmed by the maintainer, 2026-12-29), Set FTP by hand (then FTP), Plan fitness tests, max and resting heart rate, Set threshold heart rate (then threshold HR, 100–210 bpm), Fatigue fades over (4–12 days, default 7, or the constant fitted from a year of rides); the footer gives the estimate, says tests come every other cycle, and explains threshold HR and the fatigue constant ("Fatigue fades over N days for you, fitted from your last year of rides." once it's fitted).
- Weather swaps: rain chance, wind, colder than, hotter than; the footer offers indoors, strength if you train it, or a drier day.
- Focus picker: a selectable row per focus with its summary.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| FTP estimated | No FTP row; footer "FTP is estimated from your rides: 262 W.", adding "Last hard effort 6 weeks ago, so it may read low." when its hard efforts are over four weeks old |
| FTP set by hand | FTP stepper; footer names the estimate it overrides |
| Threshold HR set | Threshold HR stepper; rides without power are scored against it |
| Day with no time | "Rest" |
| Training times on | A time picker beside each day with time |

## Rules

Status: observed

- [Mac] [iPhone] Given the sections, when they show, then every value has a labelled control. preview `Profile fields`
- [Mac] [iPhone] Given the focus picker, when a focus is chosen, then it's checked and tinted. preview `Focus picker`
- [Mac] [iPhone] Given strength off, when the Strength section shows, then only the switch and what off means show; on, Sessions a week and Where. preview `Strength on`, preview `Strength off`, test `SettingsTests.swift#strengthIsOnOffThenHowManyAndWhere` (observed)
- [Mac] [iPhone] Given Training times on, when Available time shows, then each day with time has its training time beside its minutes. preview `Training times` (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given Set FTP by hand, when the user turns it on, then FTP starts at the estimate. preview `Profile fields`
- [Mac] [iPhone] Given Sex, when the user picks Female, then the rider profile reads against the women's table; Not set reads as men's ([Rider profile](../engine/rider-profile.md)). test `RiderProfileAppTests.swift#sexInTheProfilePicksTheWomensTable`, preview `Profile fields` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a hand-set FTP, when the user sets or changes it (or a test sets it), then Zephyr records when, so the rider profile reads it only while it's newer than the 20-minute best. test `RiderProfileAppTests.swift#aHandSetFTPIsStampedAndReadWhenNewerThanTheTwentyMinuteBest` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given Set threshold heart rate, when the user turns it on, then it starts at 90% of max HR. preview `Profile fields`
- [Mac] [iPhone] Given Fatigue fades over, when the user changes it, then form and readiness are recomputed with the new constant. test `DashboardAppTests.swift#fatigueConstantReshapesForm`
- [Mac] [iPhone] Given Plan fitness tests (on by default), when the user turns it off, then the plan schedules no tests from the next re-plan. test `planning.test.ts#testsAreScheduledAndCanBeTurnedOff`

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

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/ProfileFields.swift`, `app/Zephyr/Zephyr/Components/StrengthFields.swift`
- iPhone: `app/Zephyr/Zephyr/Components/ProfileFields.swift`, `app/Zephyr/Zephyr/Components/StrengthFields.swift`
