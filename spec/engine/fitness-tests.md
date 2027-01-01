# Fitness tests

The test rides and how their power turns into results: FTP, short-power bests and durability.

**Level:** engine<br>
**Used by:** [Indoor ride](../composites/indoor-ride.md), [Week planner](week-planner.md), [FTP estimation](ftp-estimation.md)

## Model

Status: observed

- Ramp: 1-minute steps of 6% from 50% FTP, in ERG. It ends on failure (under 85% of the step for 15 s, or under 50 rpm for 10 s). FTP = 75% of the best minute, a protocol convention with no validation found; the step stays fixed because peak power depends on the slope [E10] [E11].
- 20-minute test: a primed warm-up then 20 minutes all out. FTP = 93% of it: 0.95 overestimates MLSS [E2] [E3] and riders hold it for 42–51 minutes, not an hour [E4] [E5].
- Critical power test: 3 minutes all out, 20 minutes easy, then 12 minutes all out. CP from the two-point work–time line, `CP = (P12·720 − P3·180) / 540`; CP from two all-out efforts of 2–15 minutes is standard [E16]; FTP = 95% of CP, the same factor as the estimate from rides ([FTP estimation](ftp-estimation.md)): MLSS sits 5–11% below CP.
- Anaerobic test: two 20 s efforts, a minute and five minutes, all out. Results: best 20 s, 1 min and 5 min (convention: Zephyr power-profile durations; not reviewed against a study).
- Aerobic durability: 12 minutes all out fresh and again after riding that includes three 5-minute threshold efforts. The riding before the tired effort is sized per rider to 10–15 kJ/kg, aiming for 12.5: the power profile only drops after about 10 kJ/kg [E14], and 1000 kJ (about 13 kJ/kg for an amateur) cut 20-minute power by about 10% [E15]. The catalog holds the test at five lengths (one family, about 1 h 25 to 2 h 50); the week picks the one whose work before the tired effort, ridden at its targets with the rider's set FTP (or 3 W/kg when there's none), comes closest to 12.5 kJ/kg and fits the day. Results: both, tired as a share of fresh, and the work before the tired effort in kJ/kg. The threshold efforts are there because work below CP usually costs under 5% [E13]; the fatiguing work must stay the same between tests [E12], and kJ/kg is how prior work is compared [E14].
- A drop under 3% is reported as within test noise: the test–retest CV is 2.9% [E8].
- Anaerobic durability: 20 s efforts fresh and after 90 minutes. Results the same way. Sprint power drops most with prior work [E13]; the 90 minutes is convention: Zephyr.
- FTP results show a typical error: ramp ±8%, 20-minute and critical power ±5% ("279 W ± 14"), from the individual error against lab markers [E1] [E4] [E7]; the ramp is wider as its factor depends on the protocol [E10].
- A test's FTP is offered to the rider, never applied on its own; within 3% of the current FTP it says that's no real change [E8].

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Ramp step | +6% FTP per minute from 50% | convention: Zephyr; peak power depends on the slope, so it stays fixed [E10] [E11] |
| Ramp FTP | 0.75 × best 1 min | convention: common ramp-test protocols; no peer-reviewed validation found [E10] [E11] |
| Ramp failure | < 85% for 15 s or < 50 rpm for 10 s | convention: Zephyr; protocols use ad hoc cut-offs |
| 20-min FTP | 0.93 × best 20 min | [E2] [E3] [E4] [E5]: 0.95 runs high against MLSS and riders hold it 42–51 min; 0.93 sits between the convention and 0.88–0.91 |
| CP test efforts | 3 min and 12 min all out | [E6] [E16]: two efforts 2–15 min apart fit the work–time line |
| FTP from CP | 0.95 × CP | [E6] and [FTP estimation](ftp-estimation.md) E8 E9: CP about 7 W above 95%-of-20-min FTP, MLSS 5–11% below CP |
| Typical error | ramp ±8%, 20 min ±5%, CP ±5% | [E1] [E4] [E7]; ramp wider because peak power depends on the protocol [E10] |
| Real change | ≥ 3% | [E8]: test–retest CV 2.9% |
| Durability fresh/tired | 12 min after riding with 3 × 5 min at 105%; 20 s after 90 min | [E12] [E13]: work above CP is what makes the tired effort drop; convention: Zephyr for the exact block |
| Aerobic durability prior work | 10–15 kJ/kg, aiming for 12.5 | [E14] [E15]; the 12.5 middle is a Zephyr convention |
| FTP for sizing it | the rider's set FTP, else 3 W/kg | convention: Zephyr; the planner doesn't see the ride estimate |

## Rules

Status: observed

- [Engine] Given test rides, when their power is read, then FTP, bests and durability come out. test `LibraryTests.swift#testsTurnPowerIntoResults`, test `metrics-load.test.ts#testsTurnPowerIntoResults`
- [Engine] Given a 3- and a 12-minute best, when the critical power test is read, then FTP is 95% of the two-point CP; a change under 3% is no real change; FTP shows its typical error. test `LibraryTests.swift#testsTurnPowerIntoResults`, test `metrics-load.test.ts#testsTurnPowerIntoResults`
- [Engine] Given a durability test with a drop under 3%, when it's read, then it's flagged as test noise, with the work before in kJ/kg. test `LibraryTests.swift#testsTurnPowerIntoResults`, test `metrics-load.test.ts#testsTurnPowerIntoResults`
- [Engine] Given a ramp test, when the rider can't hold the step, then it moves to the cool-down. test `director_rules.rs#a_ramp_ends_when_the_rider_cracks`
- [Engine] Given an all-out step, when it plays, then the trainer is released. test `director_rules.rs#all_out_steps_release_the_trainer`
- [Engine] Given a rider's weight, when aerobic durability is tested, then the prior work is set per rider at 10–15 kJ/kg rather than a fixed block [E14] [E15]. test `nudges.test.ts#priorWorkIsSetPerRiderInsideTenToFifteenKJPerKg`, test `nudges.test.ts#theWeekPlansTheRidersLength` (confirmed by the maintainer, 2026-12-29)

### Decided

- The ramp factor stays the same for every rider, whatever their anaerobic capacity. (confirmed by the maintainer (delegated to the lead agent), 2026-12-29)
- FTP stays 0.95 × CP for riders with a large W′ too. (confirmed by the maintainer (delegated to the lead agent), 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-24

- [E1] Klitzke Borszcz F, Tramontin AF, Costa VP (2019). Is the Functional Threshold Power Interchangeable With the Maximal Lactate Steady State in Trained Cyclists? IJSPP. doi:10.1123/ijspp.2018-0572. Supports: 95% of 20 min vs MLSS, bias +1.4% ± 9.2%, typical error 4.7%, worse in less-trained riders (15 trained men). Grade: moderate
- [E2] Lillo-Beviá JR et al. (2022). Is the Functional Threshold Power a Valid Metric to Estimate the Maximal Lactate Steady State in Cyclists? J Strength Cond Res. doi:10.1519/jsc.0000000000003403. Supports: contradicts 0.95; it overestimates MLSS by 12 ± 7 W and 91% fits best (11 trained men). Grade: limited
- [E3] Inglis EC, Iannetta D, Passfield L, Murias JM (2020). Maximal Lactate Steady State Versus the 20-Minute Functional Threshold Power Test in Well-Trained Individuals. IJSPP. doi:10.1123/ijspp.2019-0214. Supports: contradicts 0.95 (MLSS about 88% of 20-min power); FTP missed a 12 W MLSS gain over 7 months. Grade: limited
- [E4] Borszcz FK et al. (2018). Functional Threshold Power in Cyclists: Validity of the Concept and Physiological Responses. Int J Sports Med. doi:10.1055/s-0044-101546. Supports: small group bias vs a 60-min trial but limits up to ±60 W; riders held it 51 ± 16 min (23 trained men). Grade: limited
- [E5] Gough LA et al. (2025). The reliability and construct validity of the functional threshold power test in trained cyclists. J Sci Cycling. doi:10.28985/1425.jsc.06. Supports: reliable, but riders held 95% for 42 ± 17 min, not an hour (22 trained men). Grade: limited
- [E6] Karsten B et al. (2021). Relationship Between the Critical Power Test and a 20-min Functional Threshold Power Test in Cycling. Front Physiol. doi:10.3389/fphys.2020.613151. Supports: CP 7 ± 13 W above FTP, limits −19 to 33 W, not interchangeable. Grade: limited
- [E7] Mackey J, Horner K (2021). What is known about the FTP20 test related to cycling? A scoping review. J Sports Sci. doi:10.1080/02640414.2021.1955515. Supports: reliable test with wide limits of agreement against physiological markers (15 studies). Grade: moderate
- [E8] Klitzke Borszcz F et al. (2020). Reliability of the Functional Threshold Power in Competitive Cyclists. Int J Sports Med. doi:10.1055/a-1018-1965. Supports: test–retest CV 2.9% for the 20-min effort, so changes under about 3% are noise. Grade: moderate
- [E9] MacInnis MJ, Thomas ACQ, Phillips SM (2019). The Reliability of 4-Minute and 20-Minute Time Trials and Their Relationships to Functional Threshold Power in Trained Cyclists. IJSPP. doi:10.1123/ijspp.2018-0100. Supports: short trials predict 60-min power (indirect for the 12-min factor; n = 8). Grade: limited
- [E10] Luttikholt H, Jones AM (2022). Effect of protocol on peak power output in continuous incremental cycle exercise tests. EJAP. doi:10.1007/s00421-021-04880-5. Supports: peak power changes with step size and length, so a ramp factor is protocol-specific. Grade: limited
- [E11] Azevedo RA et al. (2023). Different ramp-incremental slopes elicit similar VO2max and fatigability profiles despite differences in peak power output. J Appl Physiol. doi:10.1152/japplphysiol.00090.2023. Supports: steeper ramps give higher peak power at the same VO2max. Grade: limited
- [E12] Hunter B, Maunder E, Jones AM et al. (2025). Durability as an index of endurance exercise performance: Methodological considerations. Exp Physiol. doi:10.1113/ep092120. Supports: fresh-vs-tired testing; the fatiguing work sets the size of the drop and must stay identical between tests. Grade: limited
- [E13] Sánchez-Jiménez JL et al. (2025). Is intensity the most important factor in determining the amount of prior work accumulated that affects cyclists' acute durability? A systematic review. EJAP. doi:10.1007/s00421-025-05885-0. Supports: prior work below CP usually costs under 5%, above CP 10–20%; sprints drop most, 12-min power least (21 studies, mostly pros and U23). Grade: moderate
- [E14] Mateo-March M et al. (2025). Sex differences in durability: A field-based study in professional cyclists. J Sci Med Sport. doi:10.1016/j.jsams.2025.02.009. Supports: the power profile only drops after more than 10 kJ/kg of work (84 pros). Grade: limited
- [E16] Jones AM, Vanhatalo A (2017). The 'Critical Power' Concept: Applications to Sports Performance with a Focus on Intermittent High-Intensity Exercise. Sports Med 47(Suppl 1):65–78. doi:10.1007/s40279-017-0688-0. Supports: CP from two or more all-out efforts of 2–15 min via the linear work–time model. Grade: moderate
- [E15] Barsumyan A et al. (2025). Durability as an independent parameter of endurance performance in cycling. BMC Sports Sci Med Rehabil. doi:10.1186/s13102-025-01238-8. Supports: 1000 kJ at 80% of 20-min power cut 20-min power by about 10% in well-trained amateurs. Grade: limited

Disagreements and gaps:

- No peer-reviewed validation of the ramp's 0.75 factor; peak power depends on the protocol [E10] [E11].
- 0.95 × 20 min matches MLSS for the group [E1] but is often high (88–91% fits better in some studies [E2] [E3]), riders hold it for 42–51 minutes [E4] [E5], and individual error is ±25–60 W [E4] [E6] [E7].
- Nothing validates a 12-minute factor [E9].
- Two hours of endurance is below CP and usually costs under 5% [E13], about the size of test noise [E8]; the aerobic durability test may show "no change" for most riders.
- Retesting every 8 weeks is practice; only changes over about 3% are real [E8], and FTP can miss real gains [E3].

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; test protocols and results move to the backend's TypeScript engine, and riding a test (the workout player) stays on the devices ([Zephyr backend](../composites/backend.md); confirmed by the maintainer, 2026-12-29). The workout player now runs in the Rust ride engine's `sim` crate, not Swift; its goldens in `ride-engine/tests/golden/sim/` are frozen, written by the Swift suites before they were deleted, and the ramp and all-out rules' tests were ported from them (observed, 2026-12-30; [Ride engine](../composites/ride-engine.md)).

- `Packages/ZephyrKit/Sources/ZephyrKit/Models/FitnessTest.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/WorkoutPlayer.swift` (the steps a test plays)
- `ride-engine/crates/sim/src/workout/player.rs`
- `ride-engine/crates/sim/src/workout/director.rs`
- `engine/src/metrics/fitnessTest.ts`
- `engine/test/metrics-load.test.ts`
- `engine/test/metrics-curve.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/CurveGoldenTests.swift`)
- `engine/src/planning/durability.ts`
- `engine/test/nudges.test.ts`
