# Periodization

The never-ending sequence of four-week cycles and how much load each week asks for. There is no event to peak for.

**Level:** engine<br>
**Used by:** [Plan screen](../composites/plan-screen.md), [Week planner](week-planner.md)

## Model

Status: observed

- Four-week cycles, three loading weeks and a recovery week, as in the "best practice" traditional arm that matched block periodization in trained cyclists [E3]; no trial compares 3:1 with 2:1 (convention: coaching practice). Odd cycles run base, base, build, recovery; even cycles base, build, build, recovery, so the emphasis rolls over: mixed weeks do about as well as concentrated blocks [E1] [E3].
- Weekly target TSS starts from current fitness × 7 (or 42 TSS an hour of the rider's weekly hours when fitness is under 5), times a phase multiplier, times a nudge of +2.5% per cycle (up to +15%) (convention: Zephyr; no study sets these numbers).
- The recovery week asks for 0.62 of fitness × 7, about 43% under the loading weeks, inside the 41–60% volume cut of effective tapers [E4] (convention: Zephyr; tapers are not recovery weeks).
- The target is capped by about 60 TSS per available hour (convention: Zephyr) and, except in recovery weeks, by a ramp of 4 to 8 fitness points a week: fitness ÷ 8, so a low base climbs gently (Friel 2026, 5–8 a week for most athletes, practice-grade; E12 in [Training load](training-load.md)).
- Quality sessions per week: 1 in base, 2 in build, none in recovery, and never more than the riding days minus one. Mostly easy riding with a few hard sessions is how endurance athletes train [E7]; two longer interval sessions beat four shorter ones [E8]; recreational riders gain at least as much from a pyramidal week as from a polarized one [E5] [E6].
- Strength: up to 2 a week in base, 1 in build and recovery (mobility): twice a week builds strength and once a week keeps it in cyclists [E10]; heavy strength work improves cycling performance [E9] [E11].
- Each focus has its own rotation of quality categories per phase. Base weeks bring in torque work for every focus: low-cadence high-force intervals help in some small trials [E12] [E13] and not in others [E14] (convention: Zephyr for the rotations).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Cycle length | 4 weeks (3 loading + 1 recovery) | convention: coaching practice; used in both arms of [E2] [E3]; no trial of 3:1 against 2:1 found |
| Base multipliers | 1.04, then 1.08 | convention: Zephyr |
| Build multipliers | 1.10, 1.12 in week 3 | convention: Zephyr |
| Recovery multiplier | 0.62 | convention: Zephyr; a ≈43% drop, inside the 41–60% volume cut of tapers [E4], which keep intensity |
| Cycle nudge | +2.5% per cycle, max +15% | convention: Zephyr |
| Load ceiling | 60 TSS per available hour | convention: Zephyr (an average IF of about 0.77) |
| Ramp cap | +fitness ÷ 8 a week, 4–8 | convention: Friel, 5–8 a week for most riders, less at low fitness; E12 in [Training load](training-load.md) |
| Starting load | 42 TSS/h of weekly hours | convention: Zephyr (endurance riding, IF about 0.65) |
| Quality sessions | base 1, build 2, recovery 0 | [E5] [E6] [E7] [E8]: a few hard sessions in mostly easy weeks; convention: Zephyr for the counts |
| Strength sessions | base up to 2, build 1, recovery 1 | [E10]: 2 a week to build, 1 to maintain; [E9] [E11] |
| All-round base rotation | sweet spot, tempo, torque, sweet spot, sprint | convention: Zephyr; torque [E12] [E13] [E14] |
| All-round build rotation | VO2max, threshold, anaerobic, threshold | convention: Zephyr |
| Climbing base / build | sweet spot, torque, tempo / threshold, VO2max, sweet spot, threshold | convention: Zephyr; low-cadence uphill intervals [E13] |
| Sprint base / build | sprint, torque, tempo, sweet spot / anaerobic, sprint, VO2max, anaerobic | convention: Zephyr; low-cadence sprints [E12] |
| Endurance base / build | tempo, torque, sweet spot / sweet spot, threshold, tempo | convention: Zephyr |

## Rules

Status: observed

- [Engine] Given cycles 1 and 2, when phases are laid out, then they roll base, base, build, recovery and base, build, build, recovery. test `PlanningTests.swift#cyclesRollBaseBuildRecovery`
- [Engine] Given later cycles and recovery weeks, when targets are set, then load nudges up each cycle, drops in recovery and stays under the hours cap. test `PlanningTests.swift#loadNudgesUpEachCycleAndDropsInRecovery`
- [Engine] Given low and high fitness, when the ramp cap is set, then it's 4 and 8 points a week. test `DashboardTests.swift#fatigueConstantAndThresholdHeartRateAreTheRiders`
- [Engine] Given base weeks, when quality sessions rotate, then torque comes in. test `PlanningVarietyTests.swift#baseCyclesRotateTorqueIn`
- [Engine] Given a sprint focus in build, when quality sessions are picked, then they're anaerobic, sprint or VO2max. test `PlanningTests.swift#focusChangesTheQualitySessions`

## Evidence

Status: observed

Last reviewed: 2026-12-24

- [E1] Mølmen KS, Øfsteng SJ, Rønnestad BR (2019). Block periodization of endurance training: a systematic review and meta-analysis. Open Access J Sports Med. doi:10.2147/OAJSM.S180408. Supports: blocks give small gains over traditional organisation in VO2max (SMD 0.40) and Wmax (0.28), prediction intervals crossing zero, from small low-quality studies (6 pooled, 107 trained athletes). Grade: limited
- [E2] Rønnestad BR, Ellefsen S, Nygaard H et al. (2014). Effects of 12 weeks of block periodization on performance and performance indices in well-trained cyclists. Scand J Med Sci Sports. doi:10.1111/sms.12016. Supports: four-week blocks (five HIT sessions then three weeks of one) beat two HIT a week for VO2max (8.8% vs 3.7%) at equal HIT volume (15 cyclists). Grade: limited
- [E3] Almquist NW, Eriksen HB, Wilhelmsen M et al. (2022). No Differences Between 12 Weeks of Block- vs. Traditional-Periodized Training in Performance Adaptations in Trained Cyclists. Front Physiol. doi:10.3389/fphys.2022.837634. Supports: three four-week cycles with a recovery fourth week in both arms; a progressive mixed week matched blocks for 5- and 40-min power (30 trained cyclists). Grade: moderate
- [E4] Bosquet L, Montpetit J, Arvisais D, Mujika I (2007). Effects of tapering on performance: a meta-analysis. MSSE. doi:10.1249/mss.0b013e31806010e0. Supports: cutting volume 41–60% while keeping intensity and frequency works best before competition (27 studies); indirect for a recovery week. Grade: limited
- [E5] Rosenblat MA, Watt JA, Arnold JI et al. (2025). Which Training Intensity Distribution Intervention will Produce the Greatest Improvements in Maximal Oxygen Uptake and Time-Trial Performance in Endurance Athletes? A Systematic Review and Network Meta-analysis of Individual Participant Data. Sports Med. doi:10.1007/s40279-024-02149-3. Supports: no overall difference between polarized and pyramidal; recreational athletes may gain more VO2max from pyramidal, competitive ones from polarized (13 studies, 348 athletes). Grade: moderate
- [E6] Silva Oliveira P, Boppre G, Fonseca H (2024). Comparison of Polarized Versus Other Types of Endurance Training Intensity Distribution on Athletes' Endurance Performance: A Systematic Review with Meta-analysis. Sports Med. doi:10.1007/s40279-024-02034-z. Supports: polarized gives a small VO2peak edge (SMD 0.24), only in highly trained athletes and blocks under 12 weeks, and no time-trial difference (17 studies). Grade: moderate
- [E7] Stöggl TL, Sperlich B (2015). The training intensity distribution among well-trained and elite endurance athletes. Front Physiol. doi:10.3389/fphys.2015.00295. Supports: most athletes train pyramidally with a large share of easy volume; some use polarized phases. Grade: limited
- [E8] Tønnessen E, Hisdal J, Rønnestad BR (2020). Influence of Interval Training Frequency on Time-Trial Performance in Elite Endurance Athletes. Int J Environ Res Public Health. doi:10.3390/ijerph17093190. Supports: two longer interval sessions a week improved time-trial performance, four shorter ones didn't, at equal volume (15 elite skiers). Grade: limited
- [E9] Rønnestad BR, Mujika I (2014). Optimizing strength training for running and cycling endurance performance: A review. Scand J Med Sci Sports. doi:10.1111/sms.12104. Supports: heavy strength training added to endurance training has the clearest additive effect on cycling performance. Grade: limited
- [E10] Rønnestad BR, Hansen EA, Raastad T (2010). In-season strength maintenance training increases well-trained cyclists' performance. EJAP. doi:10.1007/s00421-010-1622-4. Supports: two heavy sessions a week for 12 weeks, then one a week, kept strength and muscle gains and improved 40-min power (12 cyclists). Grade: limited
- [E11] Llanos-Lagos C, Ramirez-Campillo R, Sáez de Villarreal E (2026). Heavy strength training effects on physiological determinants of endurance cyclist performance: a systematic review with meta-analysis. EJAP. doi:10.1007/s00421-025-05883-2. Supports: heavy strength training improves cycling performance (ES 0.46) through efficiency and anaerobic power, with 1–3 sessions a week and no moderation by frequency; low certainty (17 studies). Grade: moderate
- [E12] Paton CD, Hopkins WG, Cook C (2009). Effects of low- vs. high-cadence interval training on cycling performance. J Strength Cond Res. doi:10.1519/jsc.0b013e3181b3f1d3. Supports: low-cadence (60–70 rpm) sprint intervals improved peak and 4-mM power more than high-cadence ones (18 road cyclists). Grade: limited
- [E13] Nimmerichter A, Eston R, Bachl N, Williams C (2012). Effects of low and high cadence interval training on power output in flat and uphill cycling time-trials. EJAP. doi:10.1007/s00421-011-1957-5. Supports: 60 rpm uphill intervals at threshold improved uphill and flat 20-min power (18 cyclists). Grade: limited
- [E14] Kristoffersen M, Gundersen H, Leirdal S, Iversen VV (2014). Low cadence interval training at moderate intensity does not improve cycling performance in highly trained veteran cyclists. Front Physiol. doi:10.3389/fphys.2014.00034. Supports: contradicts torque work at moderate intensity: 40 rpm intervals twice a week for 12 weeks didn't help (22 veteran cyclists). Grade: limited

Disagreements and gaps:

- No study compares 3:1 with 2:1 loading, or sets the size of a recovery week; the 3:1 cycle is practice [E3], and the 43% drop borrows from taper data [E4].
- Tapers keep intensity and frequency [E4]; the recovery week drops every quality session.
- The multipliers barely progress load: a cycle averages (1.04 + 1.08 + 1.12 + 0.62) ÷ 4 ≈ 0.97 of fitness × 7 in the first cycle and about 1.0 in the next two, so fitness holds level for about twelve weeks before the nudge makes it climb. Overreaching sets in at 120–150% of baseline load (E10 in [Training load](training-load.md)), far above this.
- The ramp cap doesn't do what its name says: the code caps the week at (fitness + ramp points) × 7 × 1.05, which raises fitness by about 1.5–2 points a week, not 4–8.
- Block periodization beat mixed weeks in one small trial [E2] but not against a progressive mixed week [E3]; the pooled effect is small and uncertain [E1].
- Polarized and pyramidal distributions do about the same; recreational riders may favour pyramidal [E5] [E6], which the base rotations (sweet spot, tempo) already lean towards.
- Torque work: low-cadence high-force intervals helped in two small trials [E12] [E13] and not in one at 40 rpm and moderate intensity [E14]; transfer to amateurs is unclear.
- Strength helps cycling performance [E9] [E11]; the evidence is mostly heavy lifting, twice a week to build and once to maintain [E10].

## Open questions

- Should the cycle length adapt (for example 2:1 for older riders)? No trial compares the two [E3]. Owner: Douwe.
- Load progression: loading weeks at 1.04–1.12 of fitness × 7 hold fitness about level for the first three cycles; consider multipliers that average above 1 per cycle from the start, still well under the 120–150% that overreached cyclists (E10 in [Training load](training-load.md)). Owner: Douwe.
- Ramp cap: either size the weekly cap so fitness itself climbs 4–8 points (about fitness × 7 + 45 × ramp points per week with a 42-day constant), or describe it as "daily load up to 4–8 above fitness". Owner: Douwe.
- Keep one short quality session in recovery weeks, as tapers keep intensity [E4]? Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/Periodization.swift`
