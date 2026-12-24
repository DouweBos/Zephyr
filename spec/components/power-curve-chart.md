# Power curve chart

Best average power for every duration from 1 second to the longest ride, the last 90 days against all time, on a log time axis, with critical power and W′.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Progress screen](../composites/progress-screen.md)

## Anatomy

Status: observed

1. Title and the estimate: "CP 269 W · W′ 17 kJ", "From your best 20 minutes", or "Not enough data yet".
2. Two lines: 90 days in the accent, all time faint; ticks at 5 s, 1 m, 5 m, 20 m, 1 h.
3. Legend.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No power data | "Ride with power to see your curve." |
| Critical-power fit | CP and W′ |
| Only a 20-minute effort | "From your best 20 minutes" |

## Rules

Status: observed

- [Mac] [iPhone] Given power data, when the curve shows, then shorter durations hold higher power. test `ProgressTests.swift#powerCurveFallsWithDuration`
- [Mac] [iPhone] Given VoiceOver, when the chart is focused, then it reads the 1, 5 and 20 minute bests. preview `Power curve`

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
| iPad     | Unverified |       |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/PowerCurveChart.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Components/PowerCurveChart.swift`
