# Activity list

Activities as rows in a panel, on Today, Progress and All activities.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Today screen](../composites/today-screen.md), [Progress screen](../composites/progress-screen.md)

## Anatomy

Status: observed

1. An optional section title.
2. A row per activity: a ride or strength symbol, name, date and source, load and duration.
3. An optional footer (All activities on Today and Progress).
4. All activities: every activity grouped by month, newest first, each month headed by its count, time and load.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Ride | Bicycle symbol in the accent color |
| Strength | Strength symbol in the info color |
| No activities (All activities) | "No activities yet" |

## Rules

Status: observed

- [Mac] [iPhone] Given activities, when the list shows, then each row has its name, date, source, load and duration. preview `Activity list`
- [Mac] [iPhone] Given history, when All activities shows, then months run newest first with their totals. preview `All activities`

## Interactions

Status: observed

- [Mac] [iPhone] Given a row, when the user picks Delete (right-click on the Mac, long press on iPhone) and confirms, then the activity leaves history and load on every device. test `SyncTests.swift#aDeletedActivityStaysDeleted`
- [Mac] [iPhone] Given an activity row, when the rider taps or clicks it, then the activity's detail opens with its streams ([Progress screen](../composites/progress-screen.md)). preview `Activity list`, test `ScreensTests.swift#anActivityOpensWithItsStreamsAndAStravaLink` (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: observed

None.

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

- Mac: `app/Zephyr/Zephyr/Components/ActivityList.swift`, `app/Zephyr/Zephyr/Views/AllActivitiesView.swift`
- iPhone: `app/Zephyr/Zephyr/Components/ActivityList.swift`, `app/Zephyr/Zephyr/Views/AllActivitiesView.swift`
