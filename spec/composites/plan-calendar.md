# Plan in your calendar

An opt-in from Settings that keeps the planned sessions in a calendar of their own called Zephyr, so the week's training sits beside the rest of the rider's week in Calendar.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Session card](../components/session-card.md) (the same name, load and duration)<br>
**Used by:** [Settings and onboarding](settings-onboarding.md)

## Anatomy

Status: observed

Settings' Calendar section (signed in), on both platforms:

1. "Plan in your calendar", a switch, off until the rider turns it on.
2. On: a "Calendar" row naming the Zephyr calendar and how many sessions it holds, through which day; a spinner while it updates.
3. Access refused: a line saying Zephyr can't reach the calendars and where to allow it, and Open Settings.
4. A footer: Zephyr keeps a calendar of its own, named for the rider, with each planned session on its day, all day or at the rider's training time with an alert half an hour before, with its purpose, targets and load, a finished one saying it's done with the ride's numbers; it follows the plan as it changes and only ever touches its own events.

The calendar is called "Zephyr · <first name>" for a signed-in rider ("Zephyr" with no name), so riders sharing a Mac each find their own; it's renamed if the rider's name changes. (confirmed by the maintainer, 2026-12-29)

Each planned session from today on becomes one event in the Zephyr calendar. The backend words every event (title, notes, day, timed start and minutes, `GET /api/plan/calendar`), so it reads the same on every device; the app only writes what it answers to EventKit, with its link, and offline leaves the calendar as it was until it can ask again:

1. Title: the session's name, as on its card ("Sweet Spot 3×12", "Foundation Strength A"); "Done: Sweet Spot 3×12" once finished. (confirmed by the maintainer, 2026-12-29)
2. All day, on the session's planned day, unless the rider set a training time for that weekday (under Available time in [Profile fields](../components/profile-fields.md)): then a timed block from that time for the session's duration, the day's rides first and strength right after, with an alert 30 minutes before (convention: Zephyr, time to change and fill bottles). Without a time Zephyr never guesses one. (confirmed by the maintainer, 2026-12-29)
3. Notes: once finished, a first line "Done: 1:02:15 · 78 TSS · 215 W avg · 232 W NP · 142 bpm avg · 31.4 km" from what the ride recorded ("Done." when no ride is linked); then the workout's purpose; its duration, planned load and indoor or outdoor; for a ride, its main efforts with watts at the rider's FTP (up to four); for strength, its exercises with sets and reps; and a last line saying Zephyr planned it and keeps it up to date.
4. A link back to Zephyr, which also marks the event as this rider's Zephyr event.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Off | The switch and the footer |
| Asking | The switch on while the system asks for calendar access |
| On, updating | The Calendar row with a spinner |
| On, up to date | "Zephyr · Sam · N sessions through <day>" |
| On, nothing planned ahead | "Zephyr · Sam · no sessions ahead" |
| Access refused | The switch off, the refused line and Open Settings |
| Turning off | A dialog: remove the events and keep the calendar, remove them and delete the calendar, or cancel |
| Calendar write failed | The error in red under the row; the next plan change tries again |

## Rules

Status: observed

- [Mac] [iPhone] Given the switch on, when the plan holds sessions from today on, then each one that isn't skipped has exactly one all-day event on its day titled with its name, with its purpose, duration, load and targets in the notes. test `CalendarSyncTests.swift#eachSessionFromTodayBecomesOneAllDayEvent`
- [Mac] [iPhone] Given a strength session, when it's in the calendar, then its notes list its exercises with sets and reps. test `CalendarSyncTests.swift#strengthSessionsListTheirExercises`
- [Mac] [iPhone] Given the calendar up to date, when it updates again with nothing changed, then nothing is written. test `CalendarSyncTests.swift#syncingTwiceWritesNothingTheSecondTime`
- [Mac] [iPhone] Given a session moved, swapped, shuffled or replanned, when the plan changes, then its event follows it (day, title, notes) in place rather than being added again. test `CalendarSyncTests.swift#aSwapOrMoveUpdatesTheEventInPlace`
- [Mac] [iPhone] Given a session skipped or dropped from the plan, when the plan changes, then its event is removed. test `CalendarSyncTests.swift#skippedAndDroppedSessionsLoseTheirEvents`
- [Mac] [iPhone] Given events in the Zephyr calendar that Zephyr didn't write, or Zephyr's events before today, when it updates, then they are left exactly as they are. test `CalendarSyncTests.swift#neverTouchesEventsItDidNotWriteOrThePast`
- [Mac] Given several riders sharing the Mac, when each turns it on, then each rider's events are marked as theirs and one rider's sync never changes or removes another's. test `CalendarSyncTests.swift#ridersSharingAMacNeverTouchEachOthersEvents`
- [Mac] [iPhone] Given two events for the same session (from two devices, say), when it updates, then one stays and the other is removed. test `CalendarSyncTests.swift#duplicateEventsForASessionCollapseToOne`
- [Mac] [iPhone] Given the switch on, when the plan changes on this device or arrives from sync, then the calendar updates within a couple of seconds, once the changes settle. test `CalendarSyncTests.swift#planChangesReachTheCalendar`
- [Mac] [iPhone] Given the Calendar section, when it shows off, on or refused, then it shows the switch, the calendar row or the refused line with Open Settings. preview `Calendar settings, off`, preview `Calendar settings, on`, preview `Calendar settings, denied`, test `CalendarSyncTests.swift#theSettingsStatesRender`
- [Mac] [iPhone] Given tests or `-ZephyrMock`, when the calendar updates, then it writes to an in-memory calendar and logs the events it would write, never to the rider's calendars. test `CalendarSyncTests.swift#eachSessionFromTodayBecomesOneAllDayEvent`
- [Mac] [iPhone] Given several riders on one Mac, when their calendars are written, then each carries the rider's name ("Zephyr · Sam"). test `CalendarEventTests.swift#eachRidersCalendarCarriesTheirName` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a finished session, when its event is written, then it says it's done and carries the ride's numbers. test `calendarEvents.test.ts#says a finished session is done, with the ride's numbers, and keeps its notes`, test `CalendarEventTests.swift#aChangedTitleOrTimeRewritesTheEventInPlace` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given the plan, when the calendar updates, then its events are the backend's: titles, notes and times as the engine words them for the rider's FTP, equipment and training times. test `delivery.test.ts#answers Plan in your calendar's events from the plan, timed at the rider's training times`, test `calendarEvents.test.ts#lists a strength session's exercises for the rider's equipment` (observed)

### Decided

- The calendar switch stays per device; it doesn't sync. (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given the switch off, when the rider turns it on, then the system asks for full calendar access (only then, never at launch), and once allowed the Zephyr calendar is made and filled. test `CalendarSyncTests.swift#optingInAsksForAccessAndFillsTheCalendar`
- [Mac] [iPhone] Given access refused, when the rider turns the switch on, then it stays off and the refused line with Open Settings shows; nothing is written. test `CalendarSyncTests.swift#refusedAccessLeavesItOffAndWritesNothing`
- [Mac] [iPhone] Given the switch on, when the rider turns it off and picks remove and keep the calendar, then every Zephyr event goes and the calendar stays; picking delete removes the calendar too; cancel leaves it on. test `CalendarSyncTests.swift#turningOffRemovesZephyrsEventsAndOptionallyTheCalendar`
- [Mac] [iPhone] Given refused, when the rider taps Open Settings, then the system's calendar privacy settings open (System Settings on the Mac, Zephyr's page in Settings on the iPhone). no coverage: opening system settings isn't driven in unit tests
- [Mac] [iPhone] Given an event, when the rider opens its link in Calendar, then Zephyr opens. no coverage: URL opening isn't driven in unit tests
- [Mac] [iPhone] Given the rider picks a training time per weekday, beside the available minutes, when sessions are written, then they're timed blocks with alerts instead of all-day events. test `calendarEvents.test.ts#makes timed blocks one after another on a day with a training time, rides first`, test `CalendarEventTests.swift#theBackendsEventsBecomeTimedBlocksWithAlerts`, test `CalendarEventTests.swift#theStoreWritesTimedBlocksOnceTheRiderSetsTimes`, preview `Training times` (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: observed

- **Full access:** writing to a calendar of Zephyr's own needs full access on both platforms. Write-only access can add events to the default calendar but can't make a calendar, read events back to update or remove them, or tell Zephyr's events from the rider's, so the sync couldn't keep its promise to follow the plan and touch only its own events.
- **Per rider, per device:** the switch is kept for each rider on each device, not synced; riders sharing a Mac each get a Zephyr calendar of their own. iCloud carries one device's Zephyr calendar to the others; turning it on on both writes the same events, and each device collapses duplicates for a session to one.
- **Mock:** `-ZephyrMock` writes to an in-memory calendar and logs each would-be event (`log stream --predicate 'subsystem == "dev.houwert.zephyr" && category == "Calendar"'`); `-ZephyrCalendar YES` starts it on, `-ZephyrCalendar denied` starts it refused.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Not applicable | EventKit is Apple only; an iCal subscription feed comes later ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- Backend: `engine/src/delivery/calendarEvents.ts`, `backend/src/providers/delivery.ts` (GET /api/plan/calendar)
- Mac: `app/Zephyr/Zephyr/Views/CalendarSettingsSection.swift`, `app/Zephyr/Zephyr/Domain/CalendarSyncStore.swift`, `app/Zephyr/Zephyr/Domain/EventKitPlanCalendar.swift`, `app/Zephyr/Zephyr/Models/PlanCalendar.swift`, `app/Zephyr/Zephyr/Mocks/MockPlanCalendar.swift`
- iPhone: `app/Zephyr/Zephyr/Views/CalendarSettingsSection.swift`, `app/Zephyr/Zephyr/Domain/CalendarSyncStore.swift`, `app/Zephyr/Zephyr/Domain/EventKitPlanCalendar.swift`, `app/Zephyr/Zephyr/Models/PlanCalendar.swift`, `app/Zephyr/Zephyr/Mocks/MockPlanCalendar.swift`
