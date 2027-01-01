# Stat ring

A small progress ring with a value inside and a label under it, used in rows of dashboard stats.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Readiness card](readiness-card.md), [Block progress card](block-progress-card.md)

## Anatomy

Status: observed

1. A track ring and a progress arc from the top, clockwise, in the given color.
2. The value in the middle, shrinking to fit.
3. The label in small caps underneath.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Progress 0–1 | Arc of that share; values outside are clamped |

## Rules

Status: observed

- [Mac] [iPhone] Given VoiceOver, when a ring is focused, then it reads its label and value. preview `Stat ring`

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

Not applicable yet.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/StatRing.swift`
- iPhone: `app/Zephyr/Zephyr/Components/StatRing.swift`
