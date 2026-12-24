# Power and heart-rate zones

The zones every workout target, chart color and time-in-zone figure is written against.

**Level:** engine<br>
**Used by:** [Workout library](workout-library.md), [Workout profile](../components/workout-profile.md)

## Model

Status: observed

- Seven power zones as fractions of FTP, lower bound inclusive; the top zone is open. The bounds follow Coggan's levels [E1] except threshold, which starts at 88% rather than 91%, and neuromuscular at 150% (convention: Zephyr). Fixed fractions of a threshold are practice: they track physiological domains on average but not for each rider [E3] [E4] [E6].
- Five heart-rate zones as fractions of lactate threshold heart rate, Friel's bounds with 5a–5c merged into one top zone [E2] (convention: Friel).

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Power zone bounds | 0.56, 0.76, 0.88, 1.06, 1.21, 1.50 | convention: Coggan seven-zone model [E1], with threshold from 0.88 (Coggan 0.91) and 1.50 a Zephyr convention; fixed fractions don't match each rider's domains [E3] [E4] [E6] |
| Heart-rate zone bounds | 0.81, 0.90, 0.94, 1.00 of LTHR | convention: Friel heart-rate zones [E2]; no validation found |

## Rules

Status: observed

- [Engine] Given the zones, when they're laid out, then they're contiguous from 0 with an open top. test `MetricsTests.swift#powerZonesAreContiguous`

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

- The bounds aren't Coggan's as the code comment says: Zephyr's threshold zone starts at 0.88, Coggan's at 0.91, so sweet-spot work (88–90%) counts as threshold; and Coggan gives no 150% bound [E1].
- Zone 2's top (0.76 FTP) may sit above VT1 for many riders: VT1 is about 30% below CP [E7], about 0.72 of FTP with eFTP at 0.97 × CP ([FTP estimation](ftp-estimation.md)). Individual spread is wide [E6].
- Fixed fractions of FTP inherit FTP's error against MLSS (±25–60 W, [Fitness tests](fitness-tests.md)), and no study validates FTP-fraction zones against domains; reviews favour CP and a first threshold as anchors [E3] [E5].
- Heart-rate zones as fractions of LTHR have no validation found; only %HRmax has been tested, and it varies widely [E4] [E6].

## Open questions

- Should zone 2 be anchored to a first-threshold estimate rather than a fraction of FTP? VT1 sits near 0.72 FTP on average and varies widely [E6] [E7]. Owner: Douwe.
- Threshold zone from 0.88 or Coggan's 0.91? Either match Coggan [E1] or label the bound a Zephyr choice (sweet spot inside threshold). Owner: Douwe.

## Implementations

- `Packages/ZephyrKit/Sources/ZephyrKit/Models/Zones.swift`
