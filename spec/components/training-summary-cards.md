# Training summary cards

Three Progress cards: totals with the on-plan streak, time in power zones, and new power bests.

**Level:** component<br>
**Leads:** both<br>
**Uses:** [Training summary](../engine/training-summary.md), [Stat ring](stat-ring.md)<br>
**Used by:** [Progress screen](../composites/progress-screen.md)

## Anatomy

Status: observed

1. Totals: a period menu (7 days, 4 weeks, Year); activities, time, distance, climbing and load (a two-by-two grid when narrow); a streak line with a flame.
2. Time in zones: a bar per power zone, Z1–Z7 in zone colors, with its time, over the last four weeks; with heart rate, a "Heart rate" group of Z1–Z5 bars below them (the power group then titled "Power"), or the heart-rate group alone when no ride had power.
3. New bests: a trophy row per duration whose best of the last four weeks beats every earlier ride, with the gain in watts.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No streak | "Hit 75% of a week's plan to start a streak" with a calendar symbol |
| Streak | "N weeks in a row on plan" with a flame |
| No rides with power, intensity or heart rate | "Rides with power or heart rate fill this in." |
| Heart rate too | "Power" and "Heart rate" groups of bars |
| Heart rate only | The "Heart rate" group alone |
| No new bests | "No new power bests in the last four weeks…" |

## Rules

Status: observed

- [Mac] [iPhone] Given history, when the totals card shows, then every total and the streak show. preview `Totals`
- [Mac] [iPhone] Given rides, when time in zones shows, then each zone's bar is its share of the time. preview `Time in zones`
- [Mac] [iPhone] Given records, when new bests show, then each duration, its watts and its gain show. preview `Records`
- [Mac] [iPhone] Given rides with heart rate, when time in zones shows, then heart-rate zones show beside the power zones, and alone for rides without power ([Training summary](../engine/training-summary.md)). preview `Time in zones`, test `HeartRateZonesTests.swift#heartRateTimeInZonesIsSummedAndRidesWithoutPowerCountByHeartRateAlone` (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given the totals card, when the user picks a period, then the totals follow. preview `Totals`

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

- Mac: `app/Zephyr/Zephyr/Components/TrainingSummaryCards.swift`
- iPhone: `app/Zephyr/Zephyr/Components/TrainingSummaryCards.swift`
