import Foundation

extension WorkoutLibrary {
  // MARK: - Zone 2 variety

  static let enduranceVariety: [Entry] = [(2, 5), (2, 8), (2, 10), (2, 20), (3, 12), (4, 8), (4, 12), (5, 5), (5, 8), (1, 30)]
    .map { (sets: Int, minutes: Int) in
      Entry("end-int-\(sets)x\(minutes)", "Upper Endurance \(sets)×\(minutes)", .endurance,
            "wu10 15@66 \(sets)x(\(minutes)@75-78, 5@65) 15@66 cd5",
            "Zone 2 with blocks at the top of the zone: more aerobic work without tipping into tempo.")
    } + [60, 90, 120].map { minutes in
      let part = (minutes - 15) / 4
      return Entry("end-prog-\(minutes)", "Progressive Endurance \(minutes)", .endurance,
                   "wu10 \(part)@62 \(part)@68 \(part)@74 \(minutes - 15 - part * 3)@80 cd5",
                   "Starts easy and builds to the top of zone 2, the way a good long ride feels.", family: "end-prog")
    } + [3, 6, 8].map { reps in
      Entry("end-cad-spells-\(reps)", "Cadence Spells \(reps)×1", .endurance, "wu10 20@66 \(reps)x(1@66r105, 4@66) 20@66 cd5",
            "Easy riding with minute-long spells at a high cadence.", family: "end-cad-spells")
    } + [
      Entry("end-int-alt", "Upper Endurance Waves", .endurance, "wu10 3x(10@76, 20@66) cd5",
            "Ten minutes high in zone 2, twenty easy, three times over."),
      Entry("end-rising-90", "Rising Blocks 90", .endurance, "wu10 3x(15@65, 5@72, 5@78) cd5",
            "Each block steps up through zone 2 before settling back."),
      Entry("end-cad-pyramid", "Cadence Pyramid", .endurance,
            "wu10 15@66 1@66r95 1@66r100 1@66r105 1@66r110 1@66r105 1@66r100 1@66r95 15@66 cd5",
            "Cadence climbs a step a minute and comes back down at an easy power."),
      Entry("end-cad-pyramid-x2", "Double Cadence Pyramid", .endurance,
            "wu10 10@66 2x(1@66r95, 1@66r100, 1@66r105, 1@66r110, 1@66r105, 1@66r100, 1@66r95, 8@66) 10@66 cd5",
            "Two cadence pyramids for a smoother, faster pedal stroke."),
      Entry("end-short-30", "Short Aerobic 30", .endurance, "wu8 10@76 7@66 cd5",
            "A short ride with ten minutes high in zone 2, for the busiest days."),
      Entry("rec-openers-sprint", "Sprint Openers", .recovery, "wu10 15@60 3x(8s@!180, 2@55) 4@85 3@95 1@103 5@55 cd5",
            "Three short sprints and a quick build to threshold: legs ready for tomorrow's race or test."),
    ]

  // MARK: - Tempo variety

  static let tempoVariety: [Entry] = [(5, 5), (5, 6), (5, 8), (4, 10), (4, 12), (10, 2), (1, 30)].map { (sets: Int, minutes: Int) in
    Entry("tempo-\(sets)x\(minutes)", "Tempo \(sets)×\(minutes)", .tempo,
          sets > 1 ? "wu12 \(sets)x(\(minutes)@80-85, 3@60) cd8" : "wu12 \(minutes)@80-85 cd8",
          "Shorter tempo reps with brief recoveries: zone 3 without the long grind.")
  } + [
    Entry("tempo-pacing-5515", "Tempo Pacing 5-5-15", .tempo, "wu12 2x(5@80, 5@86, 15@78, 5@58) cd8",
          "Change pace inside the tempo zone, then hold it steady: practice for riding with others."),
    Entry("tempo-pacing-101020", "Tempo Pacing 10-10-20", .tempo, "wu12 10@78 10@85 20@80 cd8",
          "Forty minutes of tempo with a lift in the middle."),
    Entry("tempo-sprint-6x3", "Tempo with Sprint Starts 6×3", .tempo, "wu12 6x(10s@!170, 3@80, 2@55) cd8",
          "A sprint, then settle straight into tempo: control after a hard start."),
    Entry("tempo-sprint-4x5", "Tempo with Sprint Starts 4×5", .tempo, "wu12 4x(10s@!170, 5@80, 3@55) cd8",
          "Longer tempo blocks, each started with a sprint."),
    Entry("tempo-accel-3x10", "Tempo with Accelerations", .tempo, "wu12 3x(9@80, 3x(10s@150, 10s@80), 4@55) cd8",
          "Tempo blocks finished with short accelerations."),
    Entry("tempo-alt-1-3", "Tempo Waves", .tempo, "wu12 6x(1@85, 3@76) 5@55 6x(1@85, 3@76) cd8",
          "A minute of tempo, three high in zone 2, without a break."),
    Entry("tempo-long-4020", "Long Ride, 40/20s then Tempo", .tempo,
          "wu15 2x(8x(40s@120, 20s@50), 6@60) 50@68 20@82 cd10",
          "Hard efforts early, then endurance and tempo on tired legs.", longRide: true),
    Entry("tempo-long-3030", "Long Ride, 30/30s then Tempo", .tempo,
          "wu15 2x(10x(30s@125, 30s@55), 6@60) 60@68 2x(15@82, 5@60) cd10",
          "Short VO2 efforts early in a long ride, tempo near the end.", longRide: true),
    Entry("tempo-long-sprints", "Long Ride, Sprints then Tempo", .tempo,
          "wu15 8x(12s@!190, 4@65) 60@68 30@80 40@68 cd10",
          "Sprints while fresh, then a long tempo block in the second half.", longRide: true),
  ]

  // MARK: - Sweet spot variety

  static let sweetSpotVariety: [Entry] = [
    Entry("ss-float-20", "Sweet Spot Floats 20", .sweetSpot, "wu12 2x(5@88, 5@84) cd8",
          "Sweet spot that floats between two levels every five minutes."),
    Entry("ss-float-2x20", "Sweet Spot Floats 2×20", .sweetSpot, "wu12 2x(2x(5@88, 5@84), 5@55) cd8",
          "Two floating sweet spot blocks."),
    Entry("ss-float-40", "Sweet Spot Floats 40", .sweetSpot, "wu12 4x(5@88, 5@84) cd8",
          "Forty minutes floating through sweet spot without a break."),
    Entry("ss-float-50", "Sweet Spot Floats 50", .sweetSpot, "wu12 5x(5@88, 5@84) cd8",
          "Fifty unbroken minutes of floating sweet spot."),
    Entry("ss-kick-12", "Sweet Spot with Kicks 12", .sweetSpot, "wu12 3x(225s@88, 15s@130) cd8",
          "Sweet spot with a short kick every four minutes."),
    Entry("ss-kick-3x12", "Sweet Spot with Kicks 3×12", .sweetSpot, "wu12 3x(3x(225s@88, 15s@130), 5@55) cd8",
          "Three sweet spot blocks with kicks every four minutes."),
    Entry("ss-kick-2x15", "Sweet Spot with Kicks 2×15", .sweetSpot, "wu12 2x(3x(285s@88, 15s@130), 5@55) cd8",
          "Fifteen-minute blocks with a kick every five minutes."),
    Entry("ss-kick-2x19", "Sweet Spot with Kicks 2×19", .sweetSpot, "wu12 2x(4x(4@88, 15s@130), 2@88, 5@55) cd8",
          "Longer blocks, a kick every four and a quarter minutes."),
    Entry("ss-kick-2x18", "Sweet Spot with Long Kicks 2×18", .sweetSpot, "wu12 2x(3x(340s@88, 20s@135), 5@55) cd8",
          "Sweet spot with twenty-second kicks every six minutes."),
    Entry("ss-kick-24", "Sweet Spot with Kicks 24", .sweetSpot, "wu12 3x(460s@88, 20s@135) cd8",
          "One long sweet spot block, kicking every eight minutes."),
    Entry("ss-4x8-accel", "Sweet Spot 4×8 and Accelerations", .sweetSpot, "wu12 4x(8@90, 3@55) 5x(10s@150, 50s@60) cd8",
          "Sweet spot, then seated accelerations to finish."),
    Entry("ss-prog-345", "Progressive Sweet Spot 3-4-5", .sweetSpot, "wu12 2x(3@86, 4@90, 5@94, 5@55) cd8",
          "Each set climbs through sweet spot into threshold."),
    Entry("ss-alt-2x16", "Alternating Sweet Spot 2×16", .sweetSpot, "wu12 2x(4x(2@86, 2@94), 5@55) cd8",
          "Two minutes low, two minutes high in the sweet spot range."),
    Entry("ss-alt-3x16", "Alternating Sweet Spot 3×16", .sweetSpot, "wu12 3x(4x(2@86, 2@94), 5@55) cd8",
          "Three alternating sweet spot blocks."),
  ]
}
