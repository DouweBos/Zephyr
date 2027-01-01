# Power and heart-rate zones

The zones every workout target, chart color and time-in-zone figure is written against.

**Level:** engine<br>
**Used by:** [Workout library](workout-library.md), [Workout profile](../components/workout-profile.md)

## Model

Status: observed

- Seven power zones as fractions of FTP, lower bound inclusive; the top zone is open. The bounds follow Coggan's levels [E1], threshold from 91%; neuromuscular from 150% is convention: Zephyr. Fixed fractions of a threshold are practice: they track physiological domains on average but not for each rider [E3] [E4] [E6].
- Five heart-rate zones as fractions of lactate threshold heart rate, Friel's bounds with 5a–5c merged into one top zone [E2] (convention: Friel).
- Before a ride, each workout step shows how hard it should feel and its heart-rate band, read from the step's power zone (ramps by where they end, all-out steps as maximal). RPE on Borg's CR10 per power zone, from Coggan's zone descriptions (convention: Coggan, unreviewed). Heart rate per power zone as Friel's LTHR bands [E2]; none above VO2max, where efforts end before heart rate settles (convention: Zephyr).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Power zone bounds | 0.56, 0.76, 0.91, 1.06, 1.21, 1.50 | convention: Coggan seven-zone model [E1]; 1.50 a Zephyr convention; fixed fractions don't match each rider's domains [E3] [E4] [E6] |
| Heart-rate zone bounds | 0.81, 0.90, 0.94, 1.00 of LTHR | convention: Friel heart-rate zones [E2]; no validation found |
| RPE by power zone (CR10) | Z1 1–2, Z2 3–4, Z3 5–6, Z4 7, Z5 8–9, Z6 9–10, Z7 10 | unreviewed (convention: Coggan's zone descriptions) |
| Heart rate by power zone | Z1 65–81%, Z2 81–89%, Z3 90–93%, Z4 94–99%, Z5 100–106% of LTHR; none for Z6–Z7 | convention: Friel bands [E2]; Z1 floor and Z5 ceiling convention: Zephyr |

## Rules

Status: observed

- [Engine] Given the zones, when they're laid out, then they're contiguous from 0 with an open top. test `MetricsTests.swift#powerZonesAreContiguous`, test `metrics-load.test.ts#powerZonesAreContiguous`
- [Engine] Given a workout, when it's broken down for reading, then the backend folds back-to-back repeats into one block, the blocks add up to the whole workout and each step carries its zone. test `workouts.test.ts#folds repeats into blocks covering every step, and names the main efforts`, test `WorkoutBreakdownTests.swift#repeatsFoldIntoOneBlock`
- [Engine] Given a step, when it's described, then it carries its zone's RPE and heart-rate band from the catalog's zone table, and its watts at the rider's FTP, with no watts or heart rate for all-out efforts. test `WorkoutBreakdownTests.swift#stepsCarryEffortWattsAndHeartRate`, test `workouts.test.ts#serves every length of the library and its zone table`

### Decided

- Zone 2 stays a fraction of FTP. (confirmed by the maintainer, 2026-12-29)
- RPE by zone is checked against session-RPE studies at fixed %FTP in the next sports-science review. (confirmed by the maintainer, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-24

- [E1] Coggan A. Power Training Levels. TrainingPeaks. https://www.trainingpeaks.com/learn/articles/power-training-levels/. Supports: the power zone bounds, partly; levels at <55, 56–75, 76–90, 91–105, 106–120 and >121% of threshold power, no 150% bound given. Grade: practice
- [E2] Friel J. Joe Friel's Quick Guide to Setting Zones. TrainingPeaks. https://www.trainingpeaks.com/learn/articles/joe-friel-s-quick-guide-to-setting-zones/. Supports: the heart-rate bounds; cycling zones at <81, 81–89, 90–93, 94–99 and 100%+ of LTHR (split into 5a–5c). Grade: practice
- [E3] Jamnick NA, Pettitt RW, Granata C, Pyne DB, Bishop DJ (2020). An Examination and Critique of Current Methods to Determine Exercise Intensity. Sports Med. doi:10.1007/s40279-020-01322-8. Supports: contradicts fixed fractions of maximal anchors; LT1, GET and VT mark moderate–heavy, only CP or CS validly mark heavy–severe. Grade: moderate
- [E4] Iannetta D, Inglis EC, Mattu AT et al. (2020). A Critical Evaluation of Current Methods for Exercise Prescription in Women and Men. MSSE. doi:10.1249/mss.0000000000002147. Supports: fixed percentages of maximum values conform poorly to each person's domains (100 participants). Grade: moderate
- [E5] Meyler S, Bottoms L, Wellsted D, Muniz-Pumares D (2023). Variability in exercise tolerance and physiological responses to exercise prescribed relative to physiological thresholds and to maximum oxygen uptake. Exp Physiol. doi:10.1113/ep090878. Supports: anchoring to CP and GET made heavy and severe sessions more uniform than %VO2max (n = 10). Grade: limited
- [E6] Meixner B, Filipas L, Holmberg HC, Sperlich B (2025). Zone 2 Intensity: A Critical Comparison of Individual Variability in Different Submaximal Exercise Intensity Boundaries. Transl Sports Med. doi:10.1155/tsm2/2008291. Supports: zone 2 markers vary 6–29% between riders; fixed %HRmax and lactate cut-offs differ widely, VT1 and FatMax agree (50 cyclists). Grade: limited
- [E7] Galán-Rioja MÁ, González-Mohíno F, Poole DC, González-Ravé JM (2020). Relative Proximity of Critical Power and Metabolic/Ventilatory Thresholds: Systematic Review and Meta-Analysis. Sports Med. doi:10.1007/s40279-020-01314-8. Supports: VT1 sits about 30% below CP and MLSS about 11% below (9 studies, 104 participants). Grade: moderate
- [E8] Sitko S, Cirer-Sastre R, Corbi F, López-Laval I (2022). Relationship between functional threshold power, ventilatory threshold and respiratory compensation point in road cycling. J Sports Med Phys Fitness. doi:10.23736/s0022-4707.21.12285-6. Supports: FTP (95% of 20 min) sits above VT1 and close to RCP on average (46 road cyclists). Grade: limited
- [E9] Barranco-Gil D, Gil-Cabrera J, Valenzuela PL et al. (2020). Functional Threshold Power: Relationship With Respiratory Compensation Point and Effects of Various Warm-Up Protocols. IJSPP. doi:10.1123/ijspp.2019-0402. Supports: FTP correlates with RCP (r = .86–.93) but at lower power (15 cyclists). Grade: limited

Disagreements and gaps:

- Coggan gives no 150% bound for neuromuscular power; Zephyr's is a convention. Sweet spot (84–94%) now straddles tempo and threshold.
- Zone 2's top (0.76 FTP) may sit above VT1 for many riders: VT1 is about 30% below CP [E7], about 0.72 of FTP with eFTP at 0.97 × CP ([FTP estimation](ftp-estimation.md)). Individual spread is wide [E6].
- Fixed fractions of FTP inherit FTP's error against MLSS (±25–60 W, [Fitness tests](fitness-tests.md)), and no study validates FTP-fraction zones against domains; reviews favour CP and a first threshold as anchors [E3] [E5].
- Heart-rate zones as fractions of LTHR have no validation found; only %HRmax has been tested, and it varies widely [E4] [E6].

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; the backend's TypeScript engine becomes authoritative for zones and FTP, and the devices keep only the zone lookup a live ride needs, fed by the zones the backend sends. A workout's steps already come zoned and folded by the backend, with each zone's RPE and heart-rate band in the catalog's table ([Zephyr backend](../composites/backend.md); confirmed by the maintainer, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Models/Zones.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/WorkoutBreakdown.swift`
- `engine/src/metrics/zones.ts`
- `engine/src/library/served.ts`
- `engine/test/metrics-load.test.ts`
