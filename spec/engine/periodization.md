# Periodization

The never-ending sequence of four-week cycles and how much load each week asks for. There is no event to peak for.

**Level:** engine<br>
**Used by:** [Plan screen](../composites/plan-screen.md), [Week planner](week-planner.md)

## Model

Status: observed

- Four-week cycles. Odd cycles run base, base, build, recovery; even cycles base, build, build, recovery, so the emphasis rolls over.
- Weekly target TSS starts from current fitness × 7 (or 42 TSS an hour of the rider's weekly hours when fitness is under 5), times a phase multiplier, times a nudge of +2.5% per cycle (up to +15%).
- The target is capped by about 60 TSS per available hour and, except in recovery weeks, by a ramp of 4 to 8 fitness points a week: fitness ÷ 8, so a low base climbs gently (Friel 2026, 5–8 a week for most athletes, practice-grade; [Training load](training-load.md) E12).
- Quality sessions per week: 1 in base, 2 in build, none in recovery, and never more than the riding days minus one.
- Strength: up to 2 a week in base, 1 in build and recovery (mobility).
- Each focus has its own rotation of quality categories per phase. Base weeks bring in torque work for every focus.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Cycle length | 4 weeks (3 loading + 1 recovery) | unreviewed |
| Base multipliers | 1.04, then 1.08 | unreviewed |
| Build multipliers | 1.10, 1.12 in week 3 | unreviewed |
| Recovery multiplier | 0.62 | unreviewed |
| Cycle nudge | +2.5% per cycle, max +15% | unreviewed |
| Load ceiling | 60 TSS per available hour | unreviewed |
| Ramp cap | +fitness ÷ 8 a week, 4–8 | convention: Friel, 5–8 a week for most riders, less at low fitness |
| Starting load | 42 TSS/h of weekly hours | unreviewed |
| Quality sessions | base 1, build 2, recovery 0 | unreviewed |
| All-round base rotation | sweet spot, tempo, torque, sweet spot, sprint | unreviewed |
| All-round build rotation | VO2max, threshold, anaerobic, threshold | unreviewed |
| Climbing base / build | sweet spot, torque, tempo / threshold, VO2max, sweet spot, threshold | unreviewed |
| Sprint base / build | sprint, torque, tempo, sweet spot / anaerobic, sprint, VO2max, anaerobic | unreviewed |
| Endurance base / build | tempo, torque, sweet spot / sweet spot, threshold, tempo | unreviewed |

## Rules

Status: observed

- [Engine] Given cycles 1 and 2, when phases are laid out, then they roll base, base, build, recovery and base, build, build, recovery. test `PlanningTests.swift#cyclesRollBaseBuildRecovery`
- [Engine] Given later cycles and recovery weeks, when targets are set, then load nudges up each cycle, drops in recovery and stays under the hours cap. test `PlanningTests.swift#loadNudgesUpEachCycleAndDropsInRecovery`
- [Engine] Given low and high fitness, when the ramp cap is set, then it's 4 and 8 points a week. test `DashboardTests.swift#fatigueConstantAndThresholdHeartRateAreTheRiders`
- [Engine] Given base weeks, when quality sessions rotate, then torque comes in. test `PlanningVarietyTests.swift#baseCyclesRotateTorqueIn`
- [Engine] Given a sprint focus in build, when quality sessions are picked, then they're anaerobic, sprint or VO2max. test `PlanningTests.swift#focusChangesTheQualitySessions`

## Evidence

Status: observed

Last reviewed: never

Claims for the first review:

- 3:1 loading-to-recovery blocks versus 2:1 or continuous progression for amateurs, and the size of a recovery week's drop.
- Weekly load progression rates that improve fitness without excess injury or illness risk.
- Intensity distribution (polarized, pyramidal, threshold) for riders with 5–12 hours a week, and how many quality sessions a week that implies.
- Block periodization versus mixed weeks for non-elite riders.
- Low-cadence torque work: evidence for transfer to cycling performance.

## Open questions

- Should the cycle length adapt (for example 2:1 for older riders)? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/Periodization.swift`
