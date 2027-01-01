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
4. When the last hard effort is over four weeks old, a warning line: "Last hard effort 6 weeks ago, so it may read low" ("well low" after eight weeks) ([FTP estimation](../engine/ftp-estimation.md)).

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No power data | "Ride with power to see your curve." |
| Critical-power fit | CP and W′ |
| Only a 20-minute effort | "From your best 20 minutes" |
| Hard efforts over four weeks old | The warning line under the title |

## Rules

Status: observed

- [Mac] [iPhone] Given power data, when the curve shows, then shorter durations hold higher power. test `ProgressTests.swift#powerCurveFallsWithDuration`
- [Mac] [iPhone] Given VoiceOver, when the chart is focused, then it reads the 1, 5 and 20 minute bests. preview `Power curve`
- [Mac] [iPhone] Given hard efforts over four weeks old, when the curve shows, then a warning line says how old they are and that the estimate may read low. preview `Power curve, old efforts` (confirmed by the maintainer, 2026-12-29)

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

- Mac: `app/Zephyr/Zephyr/Components/PowerCurveChart.swift`
- iPhone: `app/Zephyr/Zephyr/Components/PowerCurveChart.swift`
