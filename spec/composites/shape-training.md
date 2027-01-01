# Shape your training

Lets the rider bias their plan per kind of training: more or less of it, harder or easier sessions, for this block or until changed. Applying re-plans from today and shows what changed and where the plan's rules held a nudge back.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Zone nudges](../engine/zone-nudges.md)<br>
**Used by:** [Plan screen](plan-screen.md), [Settings and onboarding](settings-onboarding.md)

## Anatomy

Status: observed

1. A line on what nudges do: Zephyr keeps the weekly load, rest days and recovery weeks, and says when a rule holds a nudge back.
2. After applying, a "What changed" card: each day of the next two weeks whose sessions changed, its date, the old sessions struck through above the new ones ("Rest" for none), a chevron on days with a session to open, then "Held back by the plan's rules" with each reason the planner gave; "Nothing in the next two weeks changed." when none did.
3. A card per focus (Endurance volume, Threshold and sweet spot, VO2max, Anaerobic and sprints, Strength; Strength only for a rider who trains it, see [Settings and onboarding](settings-onboarding.md) (observed)): its symbol, title and one-line summary, a "How much" stepper (Much less, Less, As planned, More, Much more; strength None to More), and for the three interval focuses a "How hard" stepper (Much easier to Much harder). Each stepper is minus, the step in words, plus.
4. A Train my limiter card: the same setting as on the [Progress](progress-screen.md) rider profile card, with what it leans towards and, after it switched itself off at a block's end, a note ([Rider profile](../engine/rider-profile.md)). (confirmed by the maintainer, 2026-12-29)
5. A "How long" card: This block or Until I change it, with a line saying which.
6. Toolbar: Apply; Back to my focus (secondary); Done when shown as a sheet.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No nudges | Every stepper at As planned in secondary text; Back to my focus disabled |
| A nudge set | Its step in words in the accent color, semibold |
| At a range end | That side's button dimmed and disabled |
| Not edited since opening or applying | Apply disabled |
| Applied | The What changed card above the focus cards |
| A rule held a nudge back | Its reason under "Held back by the plan's rules" |

## Rules

Status: observed

- [Mac] [iPhone] [Web] Given a rider opted out of strength, when the screen shows, then there's no Strength card. test `ShapeTrainingTests.swift#optedOutOfStrengthThereIsNoStrengthToNudge`, test `shape.test.tsx#offers no strength nudge to a rider opted out of strength` (confirmed by the maintainer, 2027-01-01)
- [Mac] [iPhone] Given nudges applied, when the plan re-plans, then only today and later change and the past stays as it was. test `ShapeTrainingTests.swift#applyingNudgesReplansFromTodayAndClearingGoesBack`
- [Mac] [iPhone] Given This block, when nudges are applied, then they end with the current four-week block, as the backend works out its end (the app sends only which); Until I change it keeps them open-ended (observed). test `ShapeTrainingTests.swift#untilChangedKeepsNudgesOpenEnded`
- [Mac] [iPhone] Given nudges applied, when the screen shows, then the What changed card lists each changed day before and after, and the plan's reasons. test `ShapeTrainingTests.swift#theControlAndWhatChangedRender`
- [Mac] [iPhone] Given any nudge, when it's shown, then it's in plain words, never a number. preview `Shape your training`
- [Mac] [iPhone] Given a stepper, when VoiceOver reads it, then it reads the focus and step, and swiping up or down steps it. preview `Nudge stepper`
- [Mac] [iPhone] Given an active nudge, when Today shows, then it mentions the nudge in one line. preview `Active nudge line`, test `ReadinessBreakTests.swift#anActiveNudgeShowsAsOneLineAndWhatChangedOpensTheDay` (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given the Train my limiter card, when the rider turns it on or off, then it changes the one setting the rider profile card shows and re-plans from today straight away, outside Apply. test `RiderProfileAppTests.swift#trainMyLimiterShowsInShapeYourTrainingToo`, preview `Train my limiter` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given the steppers, when the rider taps minus or plus, then the step moves one within its range and Apply enables. preview `Nudge stepper`
- [Mac] [iPhone] Given edits, when the rider taps Apply, then the plan re-plans from today and a toast says so. test `ShapeTrainingTests.swift#applyingNudgesReplansFromTodayAndClearingGoesBack`
- [Mac] [iPhone] Given nudges, when the rider chooses Back to my focus, then they're cleared and the plan re-plans from today. test `ShapeTrainingTests.swift#applyingNudgesReplansFromTodayAndClearingGoesBack`
- [Mac] [iPhone] Given signed out, when nudges are applied, then sign-in shows instead. test `ShapeTrainingTests.swift#signedOutNudgesAskForSignIn`
- [Mac] [iPhone] Given the What changed card, when the rider taps a day, then its session opens. preview `Plan changes`, test `ReadinessBreakTests.swift#anActiveNudgeShowsAsOneLineAndWhatChangedOpensTheDay`, `ReadinessAdviceTests.swift#aChangedDayOpensItsSession` (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: observed

- **Mac:** opened from Plan as a sheet of at least 560 × 680 points; in Settings it pushes in the form's navigation.
- **iPhone:** the same sheet from Plan, and a pushed page from Settings.
- **Assistant (Mac):** Claude can set or clear the same nudges when the rider asks, after their yes, and the sheet then shows them ([Assistant](assistant.md); observed).
- **Web:** the same, as a page at `/app/plan/shape`; What changed and the held-back reasons come from the backend's shape answer. See [Zephyr for web](web-app.md). (observed)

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

- Mac: `app/Zephyr/Zephyr/Views/ShapeTrainingView.swift`, `app/Zephyr/Zephyr/Components/NudgeStepper.swift`, `app/Zephyr/Zephyr/Components/TrainMyLimiterToggle.swift`, `app/Zephyr/Zephyr/Components/PlanChangesCard.swift`, `app/Zephyr/Zephyr/Domain/ShapeTrainingModel.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+Bias.swift`
- iPhone: `app/Zephyr/Zephyr/Views/ShapeTrainingView.swift`, `app/Zephyr/Zephyr/Components/NudgeStepper.swift`, `app/Zephyr/Zephyr/Components/PlanChangesCard.swift`, `app/Zephyr/Zephyr/Domain/ShapeTrainingModel.swift`
