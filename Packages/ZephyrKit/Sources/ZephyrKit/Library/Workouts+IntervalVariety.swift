import Foundation

extension WorkoutLibrary {
  // MARK: - Threshold variety

  static let thresholdVariety: [Entry] = [(1, 10, 0), (2, 5, 3), (3, 5, 3), (5, 5, 3), (5, 3, 2)].map { (sets: Int, minutes: Int, rest: Int) in
    Entry("thr-\(sets)x\(minutes)", "Threshold \(sets)×\(minutes)", .threshold,
          rest > 0 ? "wu15 \(sets)x(\(minutes)@98-102, \(rest)@50) cd10" : "wu15 \(minutes)@98-102 cd10",
          "Short threshold reps: a way in to FTP work, or a sharpener before a race.")
  } + (1...4).map { sets in
    Entry("thr-sts-\(sets)", "Sprint, Threshold, Sprint ×\(sets)", .threshold,
          "wu15 \(sets)x(10s@!170, 8@97, 10s@!170, 5@50) cd10",
          "A sprint into eight minutes at threshold and a sprint out of it.")
  } + [
    Entry("thr-tempo-5-10", "Threshold into Tempo 3×15", .threshold, "wu15 3x(5@100, 10@82, 4@55) cd10",
          "Threshold, then hold tempo while the legs recover."),
    Entry("thr-tempo-10-10", "Threshold into Tempo 2×20", .threshold, "wu15 2x(10@100, 10@82, 5@55) cd10",
          "Ten minutes at threshold flowing into ten of tempo."),
    Entry("thr-rising-15", "Rising Threshold 15", .threshold, "wu15 3@94 3@97 3@100 3@103 3@106 cd10",
          "Five three-minute steps from just under to just over FTP."),
    Entry("thr-rising-2x15", "Rising Threshold 2×15", .threshold, "wu15 2x(3@94, 3@97, 3@100, 3@103, 3@106, 6@50) cd10",
          "Two sets of rising threshold steps."),
    Entry("thr-climb-surge-3x10", "Climb with Surges 3×10", .threshold, "wu15 3x(3x(170s@96r75, 30s@125), 5@50) cd10",
          "Threshold at climbing cadence with surges, like attacks on a long climb."),
    Entry("thr-standing-2x18", "Standing Surges 2×18", .threshold, "wu15 2x(4x(4@96, 30s@130r65), 5@50) cd10",
          "Seated threshold broken by out-of-the-saddle surges in a big gear."),
    Entry("thr-248", "Threshold 2-4-8", .threshold, "wu15 2@102 2@50 4@100 3@50 8@97 cd10",
          "Growing efforts that settle into a long threshold block."),
    Entry("thr-248-x2", "Threshold 2-4-8 ×2", .threshold, "wu15 2x(2@102, 2@50, 4@100, 3@50, 8@97, 6@50) cd10",
          "The 2-4-8 set twice."),
    Entry("thr-ramp-3x8", "Threshold Ramps 3×8", .threshold, "wu15 3x(3@92, 2@97, 2@102, 1@!120, 6@50) cd10",
          "Each interval builds through threshold and ends in a minute all out."),
    Entry("thr-descend-20-10-5", "Descending Threshold 20-10-5", .threshold, "wu15 20@95 6@50 10@100 4@50 5@104 cd10",
          "Shorter and harder each time."),
    Entry("thr-uo-2x16", "Under-Overs 2×16", .threshold, "wu15 2x(4x(3@95, 1@106), 6@50) cd10",
          "Three minutes under FTP, one over, without a break."),
    Entry("thr-uo-2x24", "Under-Overs 2×24", .threshold, "wu15 2x(4x(5@95, 1@106), 8@50) cd10",
          "Longer unders between the surges."),
    Entry("thr-uo-2x28", "Under-Overs 2×28", .threshold, "wu15 2x(4x(6@95, 1@106), 8@50) cd10",
          "The longest under-over blocks."),
    Entry("thr-attack-hold", "Attack and Hold", .threshold, "wu15 5x(20s@160, 160s@100, 3@60) cd10",
          "Attack, then hold threshold to stay away."),
    Entry("thr-break-sprint", "Break and Sprint", .threshold, "wu15 3x(20s@160, 5@100, 10s@!180, 5@55) cd10",
          "Get away, ride at threshold, sprint for the line."),
    Entry("thr-pyramid-5x5", "Threshold Pyramid", .threshold, "wu15 5@95 3@50 5@100 3@50 5@104 3@50 5@100 3@50 5@95 cd10",
          "Five threshold reps that peak in the middle."),
    Entry("thr-pyramid-2x15", "Threshold Pyramid 2×15", .threshold, "wu15 2x(3@95, 3@100, 3@104, 3@100, 3@95, 6@50) cd10",
          "Two unbroken threshold pyramids."),
    Entry("thr-end-tempo", "Threshold, Endurance, Tempo", .threshold, "wu15 2x(10@98, 5@55) 60@68 20@82 cd10",
          "Threshold while fresh, an hour of zone 2, then tempo on tired legs.", longRide: true),
  ] + [120, 180].map { minutes in
    Entry("thr-fresh-tired-\(minutes)", "Fresh and Tired Threshold \(minutes)", .threshold,
          "wu15 10@100 5@60 \(minutes - 50)@68 10@100 cd10",
          "The same threshold effort at the start and at the end of a long ride.",
          family: "thr-fresh-tired", longRide: true)
  }

  // MARK: - VO2max variety

  static let vo2maxVariety: [Entry] = (3...5).map { sets in
    Entry("vo2-bracket-\(sets)", "Bracketed VO2 ×\(sets)", .vo2max, "wu15 \(sets)x(10s@!170, 100s@120, 10s@!170, 4@50) cd10",
          "Two minutes of VO2 work opened and closed with a sprint.")
  } + [3, 4].map { sets in
    Entry("vo2-stepdown-\(sets)", "VO2 Step-Downs ×\(sets)", .vo2max, "wu15 \(sets)x(90s@118, 150s@100, 4@85, 4@50) cd10",
          "VO2max stepping down through threshold into tempo without a break.")
  } + [
    Entry("vo2-power-pyramid", "Power Pyramid", .vo2max, "wu15 2@105 2@115 2@125 2@115 2@105 cd10",
          "Ten unbroken minutes climbing to VO2max and back."),
    Entry("vo2-power-pyramid-x2", "Power Pyramid ×2", .vo2max, "wu15 2x(2@105, 2@115, 2@125, 2@115, 2@105, 8@50) cd10",
          "Two power pyramids."),
    Entry("vo2-everything", "A Bit of Everything", .vo2max,
          "wu15 5@!108 8@55 2x(10x(30s@125, 30s@55), 4@55) 10@90 5@55 3x(10s@!180, 2@55) cd10",
          "Five minutes all out, short VO2 efforts, sweet spot and sprints in one ride."),
    Entry("vo2-race-medley", "Race Medley", .vo2max, "wu15 3x(1@125, 3@88, 20s@160, 2@85, 5@55) 2x(3@115, 3@55) cd10",
          "Surges, tempo and kicks the way a race throws them at you."),
    Entry("vo2-mixed-bag", "Mixed Bag", .vo2max,
          "wu15 3@115 3@55 2@120 3@55 1@130 3@55 30s@150 4@55 3x(40s@120, 20s@50) 5@55 cd10",
          "Shorter and harder efforts, then a few 40/20s."),
    Entry("vo2-4020-2x10", "40/20s 2×10", .vo2max, "wu15 2x(10x(40s@120, 20s@50), 6@50) cd10",
          "Ten minutes of 40/20s, twice."),
    Entry("vo2-3030-2x12", "30/30s 2×12", .vo2max, "wu15 2x(12x(30s@125, 30s@55), 6@50) cd10",
          "Twelve minutes of 30/30s, twice."),
    Entry("vo2-alt-4x3", "VO2 and Threshold Waves", .vo2max, "wu15 4x(3x(1@120, 40s@98), 4@50) cd10",
          "VO2max minutes with only threshold to recover on."),
    Entry("vo2-thr-1", "1′ VO2 into Threshold", .vo2max, "wu15 3x(1@125, 6@96, 4@50) cd10",
          "A minute over VO2max, then hold threshold."),
    Entry("vo2-thr-2", "2′ VO2 into Threshold", .vo2max, "wu15 3x(2@120, 6@96, 5@50) cd10",
          "Two minutes at VO2max, then hold threshold."),
    Entry("vo2-1050-tempo", "Micro-Bursts into Tempo", .vo2max, "wu15 3x(5x(10s@160, 50s@85), 10@82, 4@55) cd10",
          "Ten-second bursts over tempo, then steady tempo."),
    Entry("vo2-1050-2x10", "Micro-Bursts 2×10", .vo2max, "wu15 2x(10x(10s@160, 50s@80), 5@55) cd10",
          "Ten-second bursts every minute for ten minutes, twice."),
    Entry("vo2-tempo-3x6", "VO2 into Tempo 3×6", .vo2max, "wu15 3x(2@120, 4@85, 4@55) cd10",
          "Two minutes at VO2max, recovering at tempo."),
    Entry("vo2-tempo-2x10", "VO2 into Tempo 2×10", .vo2max, "wu15 2x(2@120, 8@85, 5@55) cd10",
          "Two minutes at VO2max into a long tempo block."),
    Entry("vo2-final-km", "Final Kilometre", .vo2max, "wu15 6x(1@105, 1@115, 30s@!150, 4@50) cd10",
          "Build through the last two minutes and finish all out."),
    Entry("vo2-4020-tempo", "40/20s and Tempo", .vo2max, "wu15 3x(6x(40s@120, 20s@50), 5@85, 4@55) cd10",
          "Six 40/20s, then five minutes of tempo."),
    Entry("vo2-2x3x4", "VO2max 2×(3×4)", .vo2max, "wu15 2x(3x(4@116, 3@50), 5@50) cd10",
          "Two sets of four-minute VO2max reps."),
    Entry("vo2-2x3x3", "VO2max 2×(3×3)", .vo2max, "wu15 2x(3x(3@120, 3@50), 5@50) cd10",
          "Two sets of three-minute VO2max reps."),
    Entry("vo2-10x1", "VO2max 10×1", .vo2max, "wu15 10x(1@122, 1@55) cd10",
          "Ten one-minute reps, a minute easy between."),
    Entry("vo2-6x2-6x1", "VO2max 6×2 and 6×1", .vo2max, "wu15 6x(2@122, 2@50) 5@50 6x(1@126, 1@50) cd10",
          "Two-minute reps, then harder one-minute reps."),
    Entry("vo2-ladder-up", "VO2 Ladder Up ×2", .vo2max, "wu15 2x(1@126, 1@50, 2@122, 2@50, 3@118, 3@50, 5@50) cd10",
          "Longer each time, a little easier each time."),
    Entry("vo2-ladder-down", "VO2 Ladder Down ×2", .vo2max, "wu15 2x(3@118, 3@50, 2@122, 2@50, 1@126, 6@50) cd10",
          "Shorter and harder each time."),
    Entry("vo2-race-sim", "Race Simulation", .vo2max, "wu15 30@70 2x(2@120, 3@85) 10@70 5@!110 30@68 cd10",
          "Ride in the group, cover moves, then go all out for five minutes.", longRide: true),
    Entry("vo2-breakaway", "Breakaway", .vo2max, "wu15 40@68 1@!130 20@92 5@60 40@68 3x(30s@140, 90s@95) 20@68 cd10",
          "Attack, hold the gap, and fight to stay away late in a long ride.", longRide: true),
  ] + [180, 240].map { minutes in
    Entry("vo2-long-finish-\(minutes)", "Long Ride, VO2 Finish \(minutes)", .vo2max,
          "wu15 \(minutes - 60)@68 5x(3@115, 3@55) cd15",
          "VO2max reps after hours in the saddle: the race-winning kind of fitness.",
          family: "vo2-long-finish", longRide: true)
  } + [180, 270].map { minutes in
    Entry("vo2-long-micro-\(minutes)", "Long Ride, Micro-Burst Finish \(minutes)", .vo2max,
          "wu15 \(minutes - 50)@68 2x(10x(15s@140, 15s@60), 5@60) cd15",
          "A long ride ending in bursts on tired legs.", family: "vo2-long-micro", longRide: true)
  }
}
