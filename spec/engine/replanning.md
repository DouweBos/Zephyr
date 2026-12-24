# Replanning

How the current week reshuffles after missed sessions, extra rides and tired days. Completed sessions never change.

**Level:** engine<br>
**Used by:** [Plan screen](../composites/plan-screen.md), [Today screen](../composites/today-screen.md)

## Model

Status: observed

- Each activity completes at most one planned session on its day: rides match rides, strength matches strength.
- Anything planned before today that didn't happen is missed. A missed quality session moves to the next free day this week if there is one.
- An unplanned ride of 40 TSS or more makes the next day's ride an easy spin, and moves a quality session from that day later in the week.
- Tired: today's quality session becomes an easy spin (30–60 minutes) and the hard one moves later if it can.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Extra ride that eases tomorrow | 40 TSS | unreviewed |
| Easy spin length | 30–60 min | unreviewed |

## Rules

Status: observed

- [Engine] Given an activity on a planned day, when the week replans, then the session is completed and linked. test `PlanningTests.swift#completedActivityMarksSessionDone`
- [Engine] Given a missed quality session, when the week replans, then it moves later in the week. test `PlanningTests.swift#missedKeySessionMovesLaterInTheWeek`
- [Engine] Given a big extra ride, when the week replans, then tomorrow is easy. test `PlanningTests.swift#bigExtraRideMakesTomorrowEasy`
- [Engine] Given the rider is tired, when the week replans, then today's quality session becomes recovery. test `PlanningTests.swift#tiredTurnsTodaysKeyIntoRecovery`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- Whether a missed session is better moved or dropped, and how many hard days in a row are acceptable after a move.

## Open questions

Not applicable yet.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/Replanner.swift`
