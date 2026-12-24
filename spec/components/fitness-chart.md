# Fitness chart

Fitness (42-day load), fatigue (7-day load) and form (yesterday's fitness minus fatigue) over time.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Progress screen](../composites/progress-screen.md)

## Anatomy

Status: observed

1. Title and a readout of the selected (or latest) day: date, fitness, form.
2. Chart: form as a soft area around zero, fitness as a thick accent line, fatigue as a thin line; a zero rule; monthly gridlines.
3. Legend.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No selection | Latest day in the readout |
| Scrubbing | A vertical rule and that day's numbers |

## Rules

Status: observed

- [Mac] [iPhone] Given history, when the chart shows, then the series ends today. test `ProgressTests.swift#fitnessSeriesEndsToday`
- [Mac] [iPhone] Given VoiceOver, when the chart is focused, then it reads today's fitness, fatigue and form. preview `Fitness chart`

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
| iPad     | Unverified |       |

## Open questions

- Should the chart project fitness through the planned weeks? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/FitnessChart.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Components/FitnessChart.swift`
