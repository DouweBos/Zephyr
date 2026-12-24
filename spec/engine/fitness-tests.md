# Fitness tests

The test rides and how their power turns into results: FTP, short-power bests and durability.

**Level:** engine<br>
**Used by:** [Indoor ride](../composites/indoor-ride.md), [Week planner](week-planner.md), [FTP estimation](ftp-estimation.md)

## Model

Status: observed

- Ramp: 1-minute steps of 6% from 50% FTP, in ERG. It ends on failure (under 85% of the step for 15 s, or under 50 rpm for 10 s). FTP = 75% of the best minute.
- 20-minute test: a primed warm-up then 20 minutes all out. FTP = 95% of it.
- 12-minute test: 12 minutes all out. FTP = 92% of it.
- Anaerobic test: two 20 s efforts, a minute and five minutes, all out. Results: best 20 s, 1 min and 5 min.
- Aerobic durability: 12 minutes all out fresh and again after two hours of endurance. Results: both, and tired as a share of fresh.
- Anaerobic durability: 20 s efforts fresh and after 90 minutes. Results the same way.
- A test's FTP is offered to the rider, never applied on its own.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Ramp step | +6% FTP per minute from 50% | convention: Zephyr; peak power depends on the slope, so it stays fixed [E10] [E11] |
| Ramp FTP | 0.75 × best 1 min | convention: common ramp-test protocols; no peer-reviewed validation found [E10] [E11] |
| Ramp failure | < 85% for 15 s or < 50 rpm for 10 s | convention: Zephyr; protocols use ad hoc cut-offs |
| 20-min FTP | 0.95 × best 20 min | convention: Allen and Coggan 20-minute test; group bias small [E1] [E4], individually wide and often high [E2] [E3] [E5] [E6] [E7] |
| 12-min FTP | 0.92 × best 12 min | convention: Zephyr; no validation of a 12-minute factor found [E9] |
| Durability fresh/tired | 12 min after ~2 h; 20 s after 90 min | convention: Zephyr; fresh-vs-tired is the accepted approach [E12], but endurance-only prior work may be too little [E13] [E14] [E15] |

## Rules

Status: observed

- [Engine] Given test rides, when their power is read, then FTP, bests and durability come out. test `LibraryTests.swift#testsTurnPowerIntoResults`
- [Engine] Given a ramp test, when the rider can't hold the step, then it moves to the cool-down. test `TestRideTests.swift#rampEndsWhenTheRiderCracks`
- [Engine] Given an all-out step, when it plays, then the trainer is released. test `TestRideTests.swift#allOutStepsReleaseTheTrainer`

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
- [E15] Barsumyan A et al. (2025). Durability as an independent parameter of endurance performance in cycling. BMC Sports Sci Med Rehabil. doi:10.1186/s13102-025-01238-8. Supports: 1000 kJ at 80% of 20-min power cut 20-min power by about 10% in well-trained amateurs. Grade: limited

Disagreements and gaps:

- No peer-reviewed validation of the ramp's 0.75 factor; peak power depends on the protocol [E10] [E11].
- 0.95 × 20 min matches MLSS for the group [E1] but is often high (88–91% fits better in some studies [E2] [E3]), riders hold it for 42–51 minutes [E4] [E5], and individual error is ±25–60 W [E4] [E6] [E7].
- Nothing validates a 12-minute factor [E9].
- Two hours of endurance is below CP and usually costs under 5% [E13], about the size of test noise [E8]; the aerobic durability test may show "no change" for most riders.
- Retesting every 8 weeks is practice; only changes over about 3% are real [E8], and FTP can miss real gains [E3].

## Open questions

- Should the ramp factor depend on the rider's anaerobic capacity (sprinters overestimate)? Owner: Douwe.
- Show test FTP as an estimate with a range (±5–10%) rather than a single number [E4] [E7], and treat changes under 3% as no change [E8]. Owner: Douwe.
- 20-min factor: keep 0.95, or move to 0.92–0.93 between the convention and the MLSS studies [E2] [E3]. Owner: Douwe.
- 12-min test: derive FTP from a critical-power fit (12 min plus a 3–5 min effort) instead of a fixed 0.92 [E9]. Owner: Douwe.
- Aerobic durability: add a block above threshold or set the prior work in kJ/kg (10–15) so the tired effort actually tires [E13] [E14] [E15]; report drops under 3–5% as no change. Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Models/FitnessTest.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/WorkoutPlayer.swift`
