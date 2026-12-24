# Readiness card

How ready the rider is to train today, and a one-tap check-in of how they feel, at the top of Today.

**Level:** component<br>
**Leads:** both<br>
**Uses:** [Readiness](../engine/readiness.md)<br>
**Used by:** [Today screen](../composites/today-screen.md)

## Anatomy

Status: observed

1. A ring with the 0–100 score, labelled Readiness, colored by level.
2. The headline ("You're ready to train", "Ready for steady work", "Take it easy today"), one line of advice, and a caption naming the source: "From your training load", or "From your training load and how you feel" after a check-in.
3. A chip per reason: its title, detail and points (green when positive, red when negative), wrapping to a column when they don't fit.
4. "How do you feel?" with five chips: Awful, Tired, OK, Good, Great. Today's choice is filled with the accent.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Ready (70+) | Success-colored ring |
| Steady (50–69) | Warning-colored ring |
| Recover (under 50) | Danger-colored ring |
| Checked in | The chosen chip filled, a Feeling reason among the chips, the "and how you feel" caption |
| Under two weeks of history | A gauge symbol and "Two weeks of rides and Zephyr can tell how ready you are each day."; no check-in |

## Rules

Status: observed

- [Mac] [iPhone] Given history, when the card shows, then the score, headline and every factor show; without history, the empty state. preview `Readiness`
- [Mac] [iPhone] Given VoiceOver, when the summary is focused, then it reads the score, headline, advice and factors as one element; each feeling chip is its own button, "Feeling Tired", marked selected when chosen. preview `Readiness`

## Interactions

Status: observed

- [Mac] [iPhone] Given the card, when the user taps a feeling, then today's check-in is saved and synced, the score moves by its points, and the plan is left as it is. test `DashboardAppTests.swift#checkInMovesReadinessWithoutReplanning`
- [iPhone] Given a feeling tapped, when it's saved, then a light haptic plays. no coverage: haptics have no observable output in tests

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

- Should HRV or sleep from Health feed readiness on iPhone? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/ReadinessCard.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Components/ReadinessCard.swift`
