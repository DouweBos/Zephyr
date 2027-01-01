# Workout profile

A workout's shape: a bar per step, width by duration, height by intensity, colored by power zone; ramps slope. In a live ride, a playhead marks the position and done steps dim.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Session card](session-card.md), [Session detail](../composites/session-detail.md)

## Anatomy

Status: observed

- Bars along the bottom, one per step, 1 pt apart.
- Optional playhead: a 2 pt line in the primary text color.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Static | All steps at full color |
| Live, mid-ride | Steps already done at 45% opacity, playhead at the current second |

## Rules

Status: observed

- [Mac] [iPhone] Given any workout, when the profile shows, then each step's color is its zone at its target power. preview `Workout profile`
- [Mac] [iPhone] Given VoiceOver, when the profile is focused, then it reads the step count and peak intensity. preview `Workout profile`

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

- Mac: `app/Zephyr/Zephyr/Components/WorkoutProfileView.swift`
- iPhone: `app/Zephyr/Zephyr/Components/WorkoutProfileView.swift`
