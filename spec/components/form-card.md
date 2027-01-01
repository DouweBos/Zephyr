# Form card

Today's form in words (Fresh, Neutral, Productive, Very tired) with advice, and fitness, fatigue, eFTP and W/kg.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Today screen](../composites/today-screen.md)

## Anatomy

Status: observed

1. Form state as the title, colored by meaning, with the signed form number.
2. One line of advice.
3. Four metrics: Fitness, Fatigue, eFTP, W/kg; in a row, or stacked when they don't fit.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Fresh (form ≥ 5) | Success color |
| Neutral (−10 to 5) | Primary text color |
| Productive (−30 to −10) | Form chart color |
| Very tired (below −30) | Danger color |
| No history | Neutral, zeros, FTP 200 W |

## Rules

Status: observed

- [Mac] [iPhone] Given any form, when the card shows, then the state, advice and four metrics show. preview `Form card`
- [Mac] [iPhone] Given the largest Dynamic Type size, when the metrics don't fit a row, then they stack. preview `Form card`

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
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](../composites/ipad.md)); checked on the simulator (observed) |
| Web | Missing | Not built; see [Zephyr for web](../composites/web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/FormCard.swift`
- iPhone: `app/Zephyr/Zephyr/Components/FormCard.swift`
