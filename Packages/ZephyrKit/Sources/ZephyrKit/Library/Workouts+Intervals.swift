import Foundation

extension WorkoutLibrary {
  // MARK: - Threshold and VO2max

  static let threshold: [Entry] = [
    (2, 8, 4), (3, 8, 4), (2, 10, 5), (3, 10, 5), (4, 8, 4), (2, 12, 6), (3, 12, 5), (2, 15, 6), (4, 10, 5),
    (2, 20, 8), (3, 15, 6), (1, 30, 0), (5, 6, 3), (6, 5, 2.5), (4, 12, 6), (3, 20, 8),
  ].map { (sets: Int, minutes: Int, rest: Double) in
    Entry("thr-\(sets)x\(minutes)", "Threshold \(sets)×\(minutes)", .threshold,
          rest > 0 ? "wu15 \(sets)x(\(minutes)@95-100, \(rest.clean)@50) cd10" : "wu15 \(minutes)@95-100 cd10",
          "At FTP: the effort you can hold for about an hour, the engine of every cyclist.")
  } + [
    Entry("thr-overunder-3x12", "Over-Unders 3×12", .threshold, "wu15 3x(3x(2@95, 2@105), 6@50) cd10",
          "Alternating just under and just over FTP."),
    Entry("thr-overunder-4x8", "Over-Unders 4×8", .threshold, "wu15 4x(2x(3@95, 1@110), 4@50) cd10",
          "Short surges over threshold within sustained efforts."),
    Entry("thr-climb-3x10", "Threshold Climbs 3×10", .threshold, "wu15 3x(10@96-100r70, 6@50) cd10",
          "Threshold at climbing cadence."),
    Entry("thr-ladder", "Threshold Ladder", .threshold, "wu15 6@95 3@50 9@97 4@50 12@100 5@50 cd10",
          "Growing intervals at threshold: 6, 9 and 12 minutes."),
    Entry("thr-tt-2x20", "Time Trial 2×20", .threshold, "wu15 2x(20@98-102, 10@50) cd10",
          "Race-pace efforts, steady from the first minute to the last."),
    Entry("thr-bursts-3x10", "Threshold with Kicks 3×10", .threshold, "wu15 3x(5x(105s@97, 15s@140), 5@50) cd10",
          "Threshold with short kicks, like attacks on a climb."),
  ]

  static let vo2max: [Entry] = [
    (5, 3, 3), (6, 3, 3), (4, 4, 4), (5, 4, 4), (4, 5, 5), (5, 5, 5), (6, 2, 2), (8, 2, 2), (3, 6, 6), (6, 4, 3), (7, 3, 3), (4, 6, 5),
  ].map { sets, minutes, rest in
    Entry("vo2-\(sets)x\(minutes)", "VO2max \(sets)×\(minutes)", .vo2max,
          "wu15 \(sets)x(\(minutes)@\(vo2Range(minutes: minutes)), \(rest)@50) cd10",
          "Hard intervals that push your aerobic ceiling. Breathe hard, stay smooth.")
  } + [
    Entry("vo2-3010-3x10", "30/30s 3×10", .vo2max, "wu15 3x(10x(30s@125, 30s@55), 5@50) cd10",
          "Short on/off efforts that pile up time near VO2max."),
    Entry("vo2-4020-3x8", "40/20s 3×8", .vo2max, "wu15 3x(8x(40s@120, 20s@50), 6@50) cd10",
          "Short on, shorter off: a cousin of the studied 30/15 format."),
    Entry("vo2-3015-3x13", "30/15s 3×13", .vo2max, "wu15 3x(13x(30s@118, 15s@50), 5@50) cd10",
          "Short-recovery micro-intervals: proven VO2max work."),
    Entry("vo2-pyramid", "VO2max Pyramid", .vo2max, "wu15 1@115 1@50 2@115 2@50 3@115 3@50 4@112 4@50 3@115 3@50 2@115 2@50 1@120 cd10",
          "Up and down a pyramid of VO2max efforts."),
    Entry("vo2-hill-6x3", "Hill Repeats 6×3", .vo2max, "wu15 6x(3@110-115r75, 3@50) cd10",
          "Climbing VO2max repeats at lower cadence."),
    Entry("vo2-descending", "Descending VO2max", .vo2max, "wu15 5@108 4@50 4@112 4@50 3@116 3@50 2@120 3@50 cd10",
          "Shorter and harder each time."),
    Entry("vo2-billats", "Billats 2×(6×1)", .vo2max, "wu15 2x(6x(1@125, 1@60), 6@50) cd10",
          "Minute on, minute off."),
    Entry("vo2-hardstart-5x4", "Hard-Start VO2 5×4", .vo2max, "wu15 5x(30s@140, 210s@110, 4@50) cd10",
          "A fast start drives oxygen uptake up sooner."),
  ]
}

/// Shorter VO2max efforts are ridden harder: a 2-minute rep at a 5-minute pace is barely VO2max work.
func vo2Range(minutes: Int) -> String {
  switch minutes {
  case ...2: "123-128"
  case 3: "118-122"
  case 4: "114-118"
  case 5: "112-116"
  default: "110-114"
  }
}
