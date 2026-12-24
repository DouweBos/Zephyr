# Readiness card

How ready the rider is to train today, at the top of Today.

**Level:** component<br>
**Leads:** both<br>
**Uses:** [Readiness](../engine/readiness.md)<br>
**Used by:** [Today screen](../composites/today-screen.md)

## Anatomy

Status: observed

1. A ring with the 0–100 score, labelled Readiness, colored by level.
2. The headline ("You're ready to train", "Ready for steady work", "Take it easy today") and one line of advice.
3. A chip per reason: its title, detail and points (green when positive, red when negative), wrapping to a column when they don't fit.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Ready (70+) | Success-colored ring |
| Steady (50–69) | Warning-colored ring |
| Recover (under 50) | Danger-colored ring |
| Under two weeks of history | A gauge symbol and "Two weeks of rides and Zephyr can tell how ready you are each day." |

## Rules

Status: observed

- [Mac] [iPhone] Given history, when the card shows, then the score, headline and every factor show; without history, the empty state. preview `Readiness`
- [Mac] [iPhone] Given VoiceOver, when the card is focused, then it reads the score, headline, advice and factors as one element. preview `Readiness`

## Interactions

Status: observed

Not applicable. Display only.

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
