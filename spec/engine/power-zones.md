# Power and heart-rate zones

The zones every workout target, chart color and time-in-zone figure is written against.

**Level:** engine<br>
**Used by:** [Workout library](workout-library.md), [Workout profile](../components/workout-profile.md)

## Model

Status: observed

- Seven power zones as fractions of FTP, lower bound inclusive; the top zone is open.
- Five heart-rate zones as fractions of lactate threshold heart rate.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Power zone bounds | 0.56, 0.76, 0.88, 1.06, 1.21, 1.50 | convention: Coggan seven-zone model |
| Heart-rate zone bounds | 0.81, 0.90, 0.94, 1.00 of LTHR | convention: Friel heart-rate zones |

## Rules

Status: observed

- [Engine] Given the zones, when they're laid out, then they're contiguous from 0 with an open top. test `MetricsTests.swift#powerZonesAreContiguous`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- How these fixed-fraction zones line up with physiological thresholds (LT1/VT1, LT2/VT2) across riders.

## Open questions

- Should zone 2 be anchored to a first-threshold estimate rather than a fraction of FTP? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Models/Zones.swift`
