# Strength load

How a strength session counts toward training load, so it shares one fitness and fatigue model with riding.

**Level:** engine<br>
**Used by:** [Strength session](../composites/strength-session.md), [Training load](training-load.md)

## Model

Status: observed

- Session RPE scaled to TSS: hours × (RPE / 10)² × 100, so an hour at RPE 10 equals an hour at FTP.
- From a log: the average logged RPE (the session's prescribed RPE when none was logged), times a load factor of 1 + 0.1 × the heaviest weight relative to body weight (capped at 1.5×), times the share of planned sets completed (0.3 to 1.2).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| RPE to TSS | (RPE/10)² × 100 per hour | unreviewed |
| Heavy-load uplift | up to +15% | unreviewed |
| Default RPE | 7 | unreviewed |

## Rules

Status: observed

- [Engine] Given a strength log, when it's scored, then load counts completed sets and their RPE. test `LibraryTests.swift#strengthLogLoadCountsCompletedSetsAndRPE`
- [Engine] Given any strength session, when it's planned, then its load is between 5 and 80 TSS. test `LibraryTests.swift#strengthSessionsCoverEveryEquipmentAndHaveLoad`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- Whether session RPE and power TSS can share one fitness/fatigue model, and how strength fatigue carries into riding.
- Concurrent training: strength placement relative to hard rides, and its benefit for cyclists.

## Open questions

- Should heavy lower-body strength reduce the next day's riding target? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Models/Strength.swift`
