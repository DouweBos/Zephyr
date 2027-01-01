# Week progress card

This week's load done against planned, with a dot per day and the rider's rest days marked.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Today screen](../composites/today-screen.md)

## Anatomy

Status: observed

1. "This week" and "120 of 410 TSS".
2. A progress bar.
3. Seven day dots, Monday first, with the weekday initial; today's initial in the accent color.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Rest day (no availability) | A sleeping-moon symbol |
| Nothing planned on a riding day | Empty outlined dot |
| Key session planned | Accent dot |
| Easy session planned | Faint accent dot |
| All done | Success dot |
| Missed | Grey dot |

## Rules

Status: observed

- [Mac] [iPhone] Given a week, when the card shows, then done load counts every activity in the week, planned or not. preview `Week progress`
- [Mac] [iPhone] Given VoiceOver, when a dot is focused, then it reads the day and its sessions with their status, "rest day" or "nothing planned". preview `Week progress`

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

- Mac: `app/Zephyr/Zephyr/Components/WeekProgressCard.swift`
- iPhone: `app/Zephyr/Zephyr/Components/WeekProgressCard.swift`
