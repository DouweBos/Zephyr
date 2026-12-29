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

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Ready (70+) | Success-colored ring |
| Steady (50–69) | Warning-colored ring |
| Recover (under 50) | Danger-colored ring |
| Checked in | The chosen chip filled, a Feeling reason among the chips, the "and how you feel" caption |
| Health markers counted | HRV, Resting HR and Sleep chips with value, normal range and points; "and Health" in the caption (observed) |
| Under two weeks of history | A gauge symbol and "Two weeks of rides and Zephyr can tell how ready you are each day."; no check-in |

## Rules

Status: observed

- [Mac] [iPhone] Given history, when the card shows, then the score, headline and every factor show; without history, the empty state. preview `Readiness`
- [Mac] [iPhone] Given health markers synced for today, when the card shows, then each is a chip with its value, normal range and points, and the caption names Health. preview `Readiness with Health`, test `HealthAppTests.swift#theOptInAndTheReadinessExplanationRender` (observed)
- [Mac] [iPhone] Given VoiceOver, when the summary is focused, then it reads the score, headline, advice and factors as one element; each feeling chip is its own button, "Feeling Tired", marked selected when chosen. preview `Readiness`

## Interactions

Status: observed

- [Mac] [iPhone] Given the card, when the user taps a feeling, then today's check-in is saved and synced, the score moves by its points, and the plan is left as it is. test `DashboardAppTests.swift#checkInMovesReadinessWithoutReplanning`
- [iPhone] Given a feeling tapped, when it's saved, then a light haptic plays. no coverage: haptics have no observable output in tests

## Platform notes

Status: observed

- **Mac:** health markers come from the iPhone through sync; the Mac reads no Health of its own. (observed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |

## Open questions

- Should the card link to Settings' Health section when Health is off on an iPhone with a watch? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/ReadinessCard.swift`
- iPhone: `app/Zephyr/Zephyr/Components/ReadinessCard.swift`
