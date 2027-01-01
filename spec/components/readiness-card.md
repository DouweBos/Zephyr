# Readiness card

How ready the rider is to train today, and a one-tap check-in of how they feel, at the top of Today.

**Level:** component<br>
**Leads:** both<br>
**Uses:** [Readiness](../engine/readiness.md)<br>
**Used by:** [Today screen](../composites/today-screen.md)

## Anatomy

Status: observed

1. A ring with the 0–100 score, labelled Readiness, colored by level.
2. The headline ("You're ready to train", "Ready for steady work", "Take it easy today"), one line of advice, and a caption naming the source: "From your training load", adding "how you feel" after a check-in and "Health" when health markers count ("From your training load, how you feel and Health"). (observed)
3. A chip per reason: its title, detail and points (green when positive, red when negative, plain "0" when it counted for nothing), wrapping to a column when they don't fit. Health markers are reasons too: HRV, Resting HR and Sleep, each with its value and the rider's normal range ("HRV 51 ms, normal 60–64 ms −8"), at zero when normal or on the side that isn't strain. (observed)
4. "How do you feel?" with five chips: Awful, Tired, OK, Good, Great. Today's choice is filled with the accent.
5. Once the rider has answered, "How sore are you?" with four chips: Not sore, A little, Sore, Very sore, today's filled with the accent; the answer is a Soreness reason among the chips.
6. "Can't train? Sick, injured or away", a menu of Sick, Injured and Travelling, below the check-in (and in the empty state). While a break lasts it replaces the check-in: the reason's symbol, "Plan paused: you're sick", "Day 3. Readiness leaves these days out of your normal." (or "From today. Rest up."), then "Feeling better?" with "I'm better, ease me back in" (on the first day "Changed your mind?" with "I can train today").

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Ready (70+) | Success-colored ring |
| Steady (50–69) | Warning-colored ring |
| Recover (under 50) | Danger-colored ring |
| Checked in | The chosen chip filled, a Feeling reason among the chips, the "and how you feel" caption, and the soreness question |
| Soreness answered | Its chip filled and a Soreness reason among the chips |
| Health markers counted | HRV, Resting HR and Sleep chips with value, normal range and points, each opening Health's settings; "and Health" in the caption (observed) |
| Under two weeks of history | A gauge symbol and "Two weeks of rides and Zephyr can tell how ready you are each day."; no check-in; the Can't train menu |
| Sick, injured or travelling | The paused state with its day count and "Feeling better?" instead of the check-in |

## Rules

Status: observed

- [Mac] [iPhone] Given history, when the card shows, then the score, headline and every factor show; without history, the empty state. preview `Readiness`
- [Mac] [iPhone] Given health markers synced for today, when the card shows, then each is a chip with its value, normal range and points, and the caption names Health. preview `Readiness with Health`, test `HealthAppTests.swift#theOptInAndTheReadinessExplanationRender` (observed)
- [Mac] [iPhone] Given VoiceOver, when the summary is focused, then it reads the score, headline, advice and factors as one element; each feeling chip is its own button, "Feeling Tired", marked selected when chosen. preview `Readiness`
- [Mac] [iPhone] Given the morning check-in, when the rider answers how they feel, then a second question asks how sore they are ([Readiness](../engine/readiness.md)). preview `Readiness`, test `HealthAppTests.swift#sorenessAnswersBesideTheCheckInAndCounts` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a rider who checked in as sick, injured or travelling, when Today shows on the following days, then the card asks whether they're better, and once they are, the plan eases them back into riding ([Replanning](../engine/replanning.md)). preview `Readiness break row`, test `ReadinessBreakTests.swift#comingBackAfterDaysOffEasesTheNextDays` (confirmed by the maintainer, 2026-12-29)

### Decided

- No watchOS app or Apple Watch integration: a watch's heart rate, HRV and sleep reach Zephyr only through Health. (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given the card, when the user taps a feeling, then today's check-in is saved and synced, the score moves by its points, and the plan is left as it is. test `DashboardAppTests.swift#checkInMovesReadinessWithoutReplanning`
- [Mac] [iPhone] Given the soreness question, when the rider taps an answer, then it's saved beside the check-in and synced, and the score moves by its points. test `HealthAppTests.swift#sorenessAnswersBesideTheCheckInAndCounts` (observed)
- [iPhone] Given a feeling tapped, when it's saved, then a light haptic plays. no coverage: haptics have no observable output in tests
- [iPhone] Given Health is off on an iPhone with a watch, when the card shows, then it links to Settings' Health section. test `ScreensTests.swift#healthOffOffersTheLinkToItsSettings`, preview `Readiness` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given the card, when the rider says they're sick, injured or travelling, then the plan pauses from today and those days are marked so readiness leaves them out of its baseline. test `ReadinessBreakTests.swift#aSickCheckInPausesThePlanFromTodayAndMarksTheDay` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a break started today, when the rider says they can train after all, then it's dropped and the plan picks up as it was. test `ReadinessBreakTests.swift#aSickCheckInPausesThePlanFromTodayAndMarksTheDay`
- [Mac] [iPhone] Given Health chips on the card, when the rider taps one, then Health's settings open (the iPhone's Health settings page over Today, the Mac's Settings window scrolled to Health); VoiceOver offers it as a "Health settings" action on the summary. test `HealthAppTests.swift#theCardLinksToSettingsHealthSection` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given the card, when the rider says they're sick, injured or travelling, then the plan pauses from today and those days are marked so readiness leaves them out of its baseline. no coverage: not built yet (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: observed

- **Mac:** health markers come from the iPhone through sync; the Mac reads no Health of its own. (observed)
- **iPhone:** the link ("Add HRV, resting heart rate and sleep from Health") shows whenever Health is available and off; Zephyr can't tell whether a watch is paired, so it doesn't wait for one. (observed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](../composites/ipad.md)); checked on the simulator (observed) |
| Web | Missing | Not built; see [Zephyr for web](../composites/web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/ReadinessCard.swift`, `app/Zephyr/Zephyr/Components/ReadinessBreakRow.swift`
- iPhone: `app/Zephyr/Zephyr/Components/ReadinessCard.swift`, `app/Zephyr/Zephyr/Components/ReadinessBreakRow.swift`
