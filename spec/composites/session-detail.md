# Session detail

One planned session in full, pushed from Today or Plan: its shape and steps in the rider's watts, indoor or outdoor, the weather for outdoor rides, the swap that changed it, and how to start it.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Workout profile](../components/workout-profile.md)<br>
**Used by:** [Today screen](today-screen.md), [Plan screen](plan-screen.md)

## Anatomy

Status: observed

1. Day and category, name, summary, then duration, load and intensity factor.
2. A swap banner with Undo, when a swap changed the session.
3. The completed activity's numbers, when it's done.
4. Rides: an Outdoor/Indoor picker, the workout profile and step list (time and watts), and for outdoor rides where to ride it and the forecast.
5. Strength: the exercises for the rider's equipment, with sets × reps.
6. A bottom bar with Start ride / Ride indoors now / Start strength while the session is planned.
7. Toolbar: Share as .zwo for rides.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Planned ride | Picker, profile, steps, start bar |
| Planned strength | Exercise list for the rider's equipment, start bar |
| Swapped | Caution banner naming the swap and reason, with Undo |
| Completed | Green "Done" card with time, load, NP and heart rate; no start bar |
| Session gone (plan changed) | "Session not found" |

## Rules

Status: observed

- [Mac] [iPhone] Given a ride, when the detail shows, then every step lists its duration and target in watts at the current FTP. preview `Session detail`
- [Mac] [iPhone] Given a strength session, when the detail shows, then each exercise shows the variant for the rider's equipment (gym, home or none). preview `Session detail, strength`

## Interactions

Status: observed

- [Mac] [iPhone] Given a planned ride, when the user switches Outdoor/Indoor, then the steps, duration and load update and the plan keeps the choice. preview `Session detail`
- [Mac] [iPhone] Given a swapped session, when the user taps Undo, then the original session returns. test `TodayTests.swift#weatherSwapAppliesAndUndoes`
- [Mac] [iPhone] Given a ride, when the user taps Share as .zwo, then the share sheet offers the workout file in absolute watts. no coverage: share sheets aren't UI-tested

## Platform notes

Status: observed

- **iPhone:** the share sheet is how a .zwo reaches Zwift without partner access (AirDrop, Files).
- **Mac:** Zephyr also keeps the folder Zwift reads in step automatically. A ride's bar has "Ride in Zephyr Ride" (Zephyr Ride on the route matched to it) and "Ride without the world" (the indoor ERG ride). (observed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad     | Unverified |       |

## Open questions

- Should outdoor rides be sendable to a Garmin from here, one at a time? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/SessionDetailView.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Views/SessionDetailView.swift`
