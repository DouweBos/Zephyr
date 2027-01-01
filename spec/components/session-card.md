# Session card

One planned session as a card or a row: icon by category, name, duration · load · indoor/outdoor, status, and for full cards the workout's shape and any swap.

**Level:** component<br>
**Leads:** both<br>
**Uses:** [Workout profile](workout-profile.md)<br>
**Used by:** [Today screen](../composites/today-screen.md)

## Anatomy

Status: observed

1. Category icon on a tinted tile (strength uses the info color).
2. Optional day label ("TOMORROW"), the name, then "1h 30m · 85 TSS · Outdoor"; a strength session reads its length, load and focus, "42m · 30 TSS · Whole body", with its focus's symbol. (observed)
3. Trailing status: Key pill, green check, Missed or Skipped.
4. Full style only: the workout profile, and a line describing a swap.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Planned, key session | "Key" pill in the accent color |
| Planned, easy | No trailing badge |
| Completed | Green check |
| Missed / skipped | "Missed" / "Skipped" in secondary text |
| Swapped | A swap line: moved indoors, swapped for strength, or moved from another day, with the reason |

## Rules

Status: observed

- [Mac] [iPhone] Given any session, when the card shows, then duration, load and (for rides) the variant read in one line. preview `Session card`
- [Mac] [iPhone] Given VoiceOver, when the card is focused, then it reads as one element. preview `Session card`
- [Mac] [iPhone] Given a planned strength session, when the card shows, then it reads its length, load and focus. test `StrengthLibraryTests.swift#aPlannedStrengthSessionReadsItsLengthAndFocus` (observed)

## Interactions

Status: observed

Not applicable. The card itself has no controls; screens make it a button.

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

- Mac: `app/Zephyr/Zephyr/Components/SessionCard.swift`
- iPhone: `app/Zephyr/Zephyr/Components/SessionCard.swift`
