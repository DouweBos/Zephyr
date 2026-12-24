# Periodization

The never-ending sequence of four-week cycles and how much load each week asks for. There is no event to peak for.

**Level:** engine<br>
**Used by:** [Plan screen](../composites/plan-screen.md), [Week planner](week-planner.md)

## Model

Status: observed

- Four-week cycles, three loading weeks and a recovery week, as in the "best practice" traditional arm that matched block periodization in trained cyclists [E3]; no trial compares 3:1 with 2:1 (convention: coaching practice). Odd cycles run base, base, build, recovery; even cycles base, build, build, recovery, so the emphasis rolls over: mixed weeks do about as well as concentrated blocks [E1] [E3].
- Weekly target TSS starts from current fitness × 7 (or 42 TSS an hour of the rider's weekly hours when fitness is under 5), times a phase multiplier, times a nudge of +2.5% per cycle (up to +15%) (convention: Zephyr; no study sets these numbers).
- The recovery week asks for 0.62 of fitness × 7, about 43% under the loading weeks, inside the 41–60% volume cut of effective tapers [E4] (convention: Zephyr; tapers are not recovery weeks). It drops every quality session, though when training is cut it's lost intensity that costs aerobic fitness, while frequency and duration can drop by up to two-thirds with intensity kept [E27] [E28] [E29]; over a single week the loss is likely small (convention: Zephyr).
- The target is capped by about 60 TSS per available hour (convention: Zephyr) and, except in recovery weeks, by a ramp of 4 to 8 fitness points a week: fitness ÷ 8, so a low base climbs gently (Friel 2026, 5–8 a week for most athletes, practice-grade; E12 in [Training load](training-load.md)).
- Quality sessions per week: 1 in base, 2 in build, none in recovery, and never more than the riding days minus one. Mostly easy riding with a few hard sessions is how endurance athletes train [E7]; two longer interval sessions beat four shorter ones [E8]; recreational riders gain at least as much from a pyramidal week as from a polarized one [E5] [E6]. Weeks heavy in riding between the thresholds (a threshold distribution) trail polarized ones [E19] [E20] [E21] [E22], so the base week keeps its one sweet spot or tempo session inside mostly easy riding, a pyramidal week. Two interval sessions a week is the dose in most cycling trials; in recreational cyclists on about 6 hours a week, two sessions of 4×8 minutes beat easy riding alone and beat 4×4 and 4×16 [E23], and short intervals (30/15) beat effort-matched long ones [E24]. No trial compares one quality session with two in base, or two with three (convention: Zephyr for the counts).
- Strength: up to 2 a week in base, 1 in build and recovery (mobility): twice a week builds strength and once a week keeps it in cyclists [E10]; heavy strength work improves cycling performance [E9] [E11].
- Base leans on sweet spot and tempo, build on VO2max, threshold and anaerobic work. Moving from a pyramidal to a polarized distribution did best in one trial of runners [E18], but the order of interval sessions across 12 weeks made no difference in 63 cyclists [E15], reverse periodization (intensity first) is neither better nor worse [E16], and no periodization model wins over 8–12 weeks in trained cyclists [E17]; the general-to-specific order is practice (convention: Zephyr).
- Each focus has its own rotation of quality categories per phase. Base weeks bring in torque work for every focus: low-cadence high-force intervals help in some small trials [E12] [E13] and not in others [E14] (convention: Zephyr for the rotations). Sprint focus leans on sprint and anaerobic work, which raises sprint power in trained cyclists [E26] [E12]; long intervals of 4 minutes or more improve time trials more than sprint intervals [E25], which backs threshold and long VO2max work for climbing and endurance focus [E13]. No trial tests a focus-specific rotation as a whole.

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
| Quality sessions | base 1, build 2, recovery 0 | [E5] [E6] [E7] [E8]: a few hard sessions in mostly easy weeks; [E23] [E24]: two interval sessions a week is the trial dose; convention: Zephyr for 1 in base and 0 in recovery ([E27] [E28] favour keeping some intensity) |
| Strength sessions | base up to 2, build 1, recovery 1 | [E10]: 2 a week to build, 1 to maintain; [E9] [E11] |
| All-round base rotation | sweet spot, tempo, torque, sweet spot, sprint | convention: Zephyr; one moderate session in an easy week is pyramidal [E5] [E6]; torque [E12] [E13] [E14] |
| All-round build rotation | VO2max, threshold, anaerobic, threshold | convention: Zephyr for the order; [E15] [E16] [E17]: the order of interval types barely matters; [E23] [E24] [E25]: long and short VO2max intervals |
| Climbing base / build | sweet spot, torque, tempo / threshold, VO2max, sweet spot, threshold | convention: Zephyr; low-cadence uphill intervals [E13]; long intervals for sustained power [E25] |
| Sprint base / build | sprint, torque, tempo, sweet spot / anaerobic, sprint, VO2max, anaerobic | convention: Zephyr; sprint training raises sprint power [E12] [E26] |
| Endurance base / build | tempo, torque, sweet spot / sweet spot, threshold, tempo | convention: Zephyr; contested: a build with no VO2max work is a threshold distribution, which trails polarized [E19] [E20] [E21] [E22] |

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
- [E15] Sylta Ø, Tønnessen E, Hammarström D et al. (2016). The Effect of Different High-Intensity Periodization Models on Endurance Adaptations. MSSE. doi:10.1249/MSS.0000000000001007. Supports: 24 interval sessions over 12 weeks ordered long-to-short, short-to-long or mixed gave the same 5–10% gains in 40-min power, peak power and VO2peak at equal load (63 cyclists, VO2peak about 61). Grade: moderate
- [E16] González-Ravé JM, González-Mohino F, Rodrigo-Carranza V, Pyne DB (2022). Reverse Periodization for Improving Sports Performance: A Systematic Review. Sports Med Open. doi:10.1186/s40798-022-00445-8. Supports: putting intensity before volume is no better than traditional or block periodization (11 studies, 200 athletes, only two RCTs). Grade: limited
- [E17] Galán-Rioja MÁ, Gonzalez-Ravé JM, González-Mohíno F, Seiler S (2023). Training Periodization, Intensity Distribution, and Volume in Trained Cyclists: A Systematic Review. IJSPP. doi:10.1123/ijspp.2022-0302. Supports: no periodization model is favoured over 8–12 weeks in trained road cyclists; traditional periodization used pyramidal weeks at 7.5–10.8 h a week (7 studies). Grade: limited
- [E18] Filipas L, Bonato M, Gallo G, Codella R (2022). Effects of 16 weeks of pyramidal and polarized training intensity distributions in well-trained endurance runners. Scand J Med Sci Sports. doi:10.1111/sms.14101. Supports: eight weeks pyramidal then eight polarized beat either alone or the reverse at equal load (60 runners); other sport. Grade: limited
- [E19] Neal CM, Hunter AM, Brennan L et al. (2013). Six weeks of a polarized training-intensity distribution leads to greater physiological and performance adaptations than a threshold model in trained cyclists. J Appl Physiol. doi:10.1152/japplphysiol.00652.2012. Supports: 80/0/20 at 6.4 h a week beat 57/43/0 at 7.5 h for peak power, lactate threshold and high-intensity capacity (12 cyclists, crossover). Grade: limited
- [E20] Stöggl T, Sperlich B (2014). Polarized training has greater impact on key endurance variables than threshold, high intensity, or high volume training. Front Physiol. doi:10.3389/fphys.2014.00033. Supports: over nine weeks polarized gave the largest VO2peak and performance gains; threshold and high-volume training didn't improve them (48 runners, cyclists, triathletes and skiers). Grade: limited
- [E21] Rosenblat MA, Perrotta AS, Vicenzino B (2019). Polarized vs. Threshold Training Intensity Distribution on Endurance Sport Performance: A Systematic Review and Meta-Analysis of Randomized Controlled Trials. J Strength Cond Res. doi:10.1519/JSC.0000000000002618. Supports: polarized beat threshold for time-trial performance (ES −0.66; 3 pooled studies, low quality). Grade: limited
- [E22] Muñoz I, Seiler S, Bautista J et al. (2014). Does polarized training improve performance in recreational runners? IJSPP. doi:10.1123/ijspp.2012-0350. Supports: 77/3/20 improved 10 km more than 46/35/19 over 10 weeks (30 recreational runners); other sport. Grade: limited
- [E23] Seiler S, Jøranson K, Olesen BV, Hetlelid KJ (2013). Adaptations to aerobic interval training: interactive effects of exercise intensity and total work duration. Scand J Med Sci Sports. doi:10.1111/j.1600-0838.2011.01351.x. Supports: in recreational cyclists on about 6 h a week, two interval sessions a week for 7 weeks beat easy riding alone, and 4×8 min (32 min at about 90% HRmax) beat 4×4 and 4×16 (35 cyclists). Grade: moderate
- [E24] Rønnestad BR, Hansen J, Vegge G, Tønnessen E, Slettaløkken G (2015). Short intervals induce superior training adaptations compared with long intervals in cyclists - an effort-matched approach. Scand J Med Sci Sports. doi:10.1111/sms.12165. Supports: two sessions a week of 30/15 short intervals raised VO2max 8.7% against 2.6% for effort-matched long intervals over 10 weeks (16 cyclists). Grade: limited
- [E25] Rosenblat MA, Perrotta AS, Thomas SG (2020). Effect of High-Intensity Interval Training Versus Sprint Interval Training on Time-Trial Performance: A Systematic Review and Meta-analysis. Sports Med. doi:10.1007/s40279-020-01264-1. Supports: interval work of 4 minutes or more improved time trials about 2% more than sprint intervals; no VO2max difference (6 studies, active and trained people). Grade: limited
- [E26] Creer AR, Ricard MD, Conlee RK, Hoyt GL, Parcell AC (2004). Neural, metabolic, and performance adaptations to four weeks of high intensity sprint-interval training in trained cyclists. Int J Sports Med. doi:10.1055/s-2004-819945. Supports: two short sprint sessions a week on top of endurance training raised muscle activation and sprint work (17 trained cyclists; the control also improved). Grade: limited
- [E27] Hickson RC, Foster C, Pollock ML, Galassi TM, Rich S (1985). Reduced training intensities and loss of aerobic power, endurance, and cardiac growth. J Appl Physiol. doi:10.1152/jappl.1985.58.2.492. Supports: cutting intensity by a third or two-thirds for 15 weeks lost VO2max and endurance despite unchanged frequency and duration (12 untrained subjects). Grade: limited
- [E28] Hickson RC, Rosenkoetter MA (1981). Reduced training frequencies and maintenance of increased aerobic power. MSSE. doi:10.1249/00005768-198101000-00011. Supports: VO2max held for 15 weeks on 2 or 4 days a week instead of 6 when intensity and duration were kept (12 young adults). Grade: limited
- [E29] Hickson RC, Kanakis C, Davis JR, Moore AM, Rich S (1982). Reduced training duration effects on aerobic power, endurance, and cardiac growth. J Appl Physiol. doi:10.1152/jappl.1982.53.1.225. Supports: VO2max held with sessions cut by up to two-thirds when intensity and frequency were kept; long endurance dropped at the deepest cut (13 young adults). Grade: limited

Disagreements and gaps:

- No study compares 3:1 with 2:1 loading, or sets the size of a recovery week; the 3:1 cycle is practice [E3], and the 43% drop borrows from taper data [E4].
- Tapers keep intensity and frequency [E4]; the recovery week drops every quality session.
- The multipliers barely progress load: a cycle averages (1.04 + 1.08 + 1.12 + 0.62) ÷ 4 ≈ 0.97 of fitness × 7 in the first cycle and about 1.0 in the next two, so fitness holds level for about twelve weeks before the nudge makes it climb. Overreaching sets in at 120–150% of baseline load (E10 in [Training load](training-load.md)), far above this.
- The ramp cap doesn't do what its name says: the code caps the week at (fitness + ramp points) × 7 × 1.05, which raises fitness by about 1.5–2 points a week, not 4–8.
- Block periodization beat mixed weeks in one small trial [E2] but not against a progressive mixed week [E3]; the pooled effect is small and uncertain [E1].
- Polarized and pyramidal distributions do about the same; recreational riders may favour pyramidal [E5] [E6], which the base rotations (sweet spot, tempo) already lean towards. A threshold distribution (much riding between the thresholds, little above) trails polarized in small trials [E19] [E20] [E21] [E22]: one sweet spot session in an easy week is pyramidal, but the endurance focus build (sweet spot, threshold, tempo, no VO2max) leans threshold.
- Base to build: the evidence doesn't favour any order. Pyramidal then polarized did best in runners [E18], but ordering interval types made no difference in cyclists [E15], reverse periodization is no better [E16], and no model wins in trained cyclists [E17]. The base-then-build roll is defensible as practice, not as an evidence-backed requirement.
- Quality-session counts: cycling trials almost all use two interval sessions a week [E23] [E24] [E15], and two beat easy riding alone in recreational cyclists [E23]; the base phase's single session is under that dose. No trial compares two with three a week in amateurs.
- Interval dose: 4×8 minutes (32 minutes of work) beat 4×4 and 4×16 in recreational cyclists [E23]; 30/15 short intervals beat long ones in trained cyclists [E24]; long intervals help time trials more than sprint intervals [E25]. The rotation doesn't yet aim for a dose of time at high intensity per session.
- Recovery weeks: reduced training keeps fitness when intensity is kept and loses it when intensity drops [E27] [E28] [E29], from untrained subjects over 15 weeks; nothing tests one quality session in a single recovery week.
- Focus: sprint training raises sprint power [E26] [E12], long intervals help sustained power more [E25]; no trial tests a focus-specific rotation.
- Torque work: low-cadence high-force intervals helped in two small trials [E12] [E13] and not in one at 40 rpm and moderate intensity [E14]; transfer to amateurs is unclear.
- Strength helps cycling performance [E9] [E11]; the evidence is mostly heavy lifting, twice a week to build and once to maintain [E10].

## Open questions

- Should the cycle length adapt (for example 2:1 for older riders)? No trial compares the two [E3]. Owner: Douwe.
- Load progression: loading weeks at 1.04–1.12 of fitness × 7 hold fitness about level for the first three cycles; consider multipliers that average above 1 per cycle from the start, still well under the 120–150% that overreached cyclists (E10 in [Training load](training-load.md)). Owner: Douwe.
- Ramp cap: either size the weekly cap so fitness itself climbs 4–8 points (about fitness × 7 + 45 × ramp points per week with a 42-day constant), or describe it as "daily load up to 4–8 above fitness". Owner: Douwe.
- Keep one short quality session in recovery weeks, as tapers keep intensity [E4] and reduced training only holds fitness when intensity is kept [E27] [E28] [E29]? Owner: Douwe.
- Base quality sessions: consider 2 a week in base (one sweet spot or tempo, one threshold or torque), as two interval sessions a week is the dose in cycling trials and beat easy riding alone in recreational cyclists [E23]; keep the riding-days-minus-one limit. Owner: Douwe.
- Endurance focus build: add VO2max (long intervals of 4–8 minutes) to the rotation, since a build of sweet spot, threshold and tempo is a threshold distribution, which trails polarized [E19] [E20] [E21] [E22], and long intervals help sustained power [E23] [E25]. Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Planning/Periodization.swift`
