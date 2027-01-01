# Fitness chart

Fitness (42-day load), fatigue (7-day load) and form (yesterday's fitness minus fatigue) over time, and where they're heading if the rider follows the plan.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Progress screen](../composites/progress-screen.md)

## Anatomy

Status: observed

1. Title and a readout of the selected (or latest) day: date, fitness, form.
2. Chart: form as a soft area around zero, fitness as a thick accent line, fatigue as a thin line; a zero rule; monthly gridlines.
3. Forecast: from today to the end of the planned weeks, the same three series dashed and faded, past a dotted rule at today ([Training load](../engine/training-load.md) has the maths). (observed)
4. Legend, with "Forecast from your plan" as a dashed swatch when the forecast shows; it wraps to a column when the row doesn't fit. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No selection | Latest day in the readout |
| Scrubbing | A vertical rule and that day's numbers; a forecast day reads "Forecast" before its date |
| Planned weeks ahead | The forecast past today, and its legend entry |
| No plan ahead | No forecast, no today rule, no legend entry |

## Rules

Status: observed

- [Mac] [iPhone] Given history, when the chart shows, then the series ends today. test `ProgressTests.swift#fitnessSeriesEndsToday`
- [Mac] [iPhone] Given VoiceOver, when the chart is focused, then it reads today's fitness, fatigue and form, then the forecast's last day. preview `Fitness chart`
- [Mac] [iPhone] Given a plan ahead, when the chart shows, then the forecast starts at today's point and runs to the plan's last day. test `ProgressTests.swift#forecastStartsTodayAndFollowsThePlan`, test `ProgressTests.swift#forecastChartRenders` (observed)
- [Mac] [iPhone] Given a replan, swap or skip, when the plan changes, then the forecast is redrawn from the new plan. test `ProgressTests.swift#forecastStartsTodayAndFollowsThePlan` (observed)

### Decided

- The forecast of fitness through the planned weeks stays as built, and it doesn't reach past the planned weeks. (confirmed by the maintainer (delegated to the lead agent), 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given the chart, when the user drags or hovers across it, then the readout follows. preview `Fitness chart`

## Platform notes

Status: observed

- **Mac:** hovering selects, as in Apple's charts.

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

- Mac: `app/Zephyr/Zephyr/Components/FitnessChart.swift`
- iPhone: `app/Zephyr/Zephyr/Components/FitnessChart.swift`
