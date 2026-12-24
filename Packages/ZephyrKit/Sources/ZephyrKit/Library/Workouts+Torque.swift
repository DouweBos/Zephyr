import Foundation

extension WorkoutLibrary {
  // MARK: - Anaerobic and sprint variety

  static let anaerobicVariety: [Entry] = [
    Entry("ana-long-sprints", "Long Sprints", .anaerobic, "wu15 3x(20s@!170, 4@50) 3x(40s@!140, 5@50) 2x(1@!125, 6@50) cd10",
          "All-out efforts growing from twenty seconds to a minute."),
    Entry("ana-2040-2x7", "20/40s 2×7", .anaerobic, "wu15 2x(7x(20s@150, 40s@55), 6@50) cd10",
          "Twenty seconds hard every minute."),
    Entry("ana-2040-3x5", "20/40s 3×5", .anaerobic, "wu15 3x(5x(20s@150, 40s@55), 5@50) cd10",
          "Shorter sets of twenty seconds hard every minute."),
    Entry("ana-allout-5x1", "All-Out Minutes 5×1", .anaerobic, "wu15 5x(1@!130, 5@50) cd10",
          "Five minutes ridden as hard as you can, fully recovered between."),
    Entry("ana-allout-6x40s", "All-Out 6×40s", .anaerobic, "wu15 6x(40s@!140, 5@50) cd10",
          "Forty seconds flat out, six times."),
    Entry("ana-allout-tempo", "All-Out Minutes and Tempo", .anaerobic, "wu15 5x(1@!130, 4@50) 3x(15@82, 4@55) cd10",
          "Anaerobic minutes first, then long tempo on heavy legs.", longRide: true),
  ]

  static let sprintVariety: [Entry] = [
    Entry("spr-6x12s", "Sprints 6×12s", .sprint, "wu15 6x(12s@!200, 4@50) 15@65 cd10",
          "Twelve-second sprints with full recovery."),
    Entry("spr-pyramid", "Sprint Pyramid ×2", .sprint,
          "wu15 2x(6s@!220, 3@50, 10s@!210, 4@50, 15s@!200, 5@50, 10s@!210, 4@50, 6s@!220, 6@50) cd10",
          "Sprints growing and shrinking, twice."),
    Entry("spr-seated-tempo", "Seated Sprints and Tempo", .sprint, "wu15 6x(12s@!190r100, 4@55) 3x(10@82, 4@55) cd10",
          "Seated sprints for leg speed, then tempo."),
    Entry("spr-leadout-long", "Long Lead-Outs", .sprint, "wu15 5x(1@100, 30s@!170, 8@50) 10@65 cd10",
          "A minute at threshold, then a long sprint off the front."),
    Entry("spr-increasing", "Increasing Sprints ×2", .sprint, "wu15 2x(5s@!180, 3@50, 5s@!200, 3@50, 5s@!220, 6@50) 10@65 cd10",
          "Three short sprints, each harder than the last."),
    Entry("spr-2x4x12s", "Sprints 2×(4×12s)", .sprint, "wu15 2x(4x(12s@!200, 3@50), 6@55) 10@65 cd10",
          "Two sets of four all-out sprints."),
    Entry("spr-standing-2x4", "Standing Starts 2×4", .sprint, "wu15 2x(4x(6s@!230r60, 3@50), 6@55) 10@65 cd10",
          "Six-second jumps from a crawl in a big gear."),
  ]

  // MARK: - Torque (on-bike strength)

  static let torque: [Entry] = [3, 5, 6].map { reps in
    Entry("torque-\(reps)x1", "Torque \(reps)×1", .torque, "wu15 \(reps)x(1@95r60, 3@65r90) cd10",
          "A minute at threshold at 60 rpm: strength you can use on the bike.")
  } + [4, 5].map { reps in
    Entry("torque-2x\(reps)x1", "Torque 2×(\(reps)×1)", .torque, "wu15 2x(\(reps)x(1@95r60, 2@65r90), 5@60) cd10",
          "Two sets of low-cadence minutes at threshold.")
  } + [3, 5].map { reps in
    Entry("torque-\(reps)x90s", "Torque \(reps)×90s", .torque, "wu15 \(reps)x(90s@95r60, 3@65r90) cd10",
          "Longer low-cadence efforts at threshold.")
  } + [(1, 10), (2, 10), (3, 10), (2, 8), (3, 8), (4, 8), (5, 5)].map { (sets: Int, minutes: Int) in
    Entry("torque-long-\(sets)x\(minutes)", "Long Torque \(sets)×\(minutes)", .torque,
          sets > 1 ? "wu15 \(sets)x(\(minutes)@85r60, 5@60r90) cd10" : "wu15 \(minutes)@85r60 cd10",
          "Sweet spot at 60 rpm: muscular endurance for long climbs.")
  } + [4, 6].map { reps in
    Entry("torque-lowhigh-\(reps)", "Low and High Cadence ×\(reps)", .torque, "wu15 \(reps)x(1@92r60, 2@75r110) cd10",
          "A minute grinding, two spinning: switch between force and speed.")
  } + [4, 5].map { reps in
    Entry("torque-lowhigh-2x\(reps)", "Low and High Cadence 2×\(reps)", .torque,
          "wu15 2x(\(reps)x(1@92r60, 2@75r110), 5@55) cd10",
          "Two sets switching between grinding and spinning.")
  } + [5, 10, 15].map { minutes in
    Entry("torque-tempo-3x\(minutes)", "Torque and Fast Tempo 3×\(minutes)", .torque,
          "wu15 3x(2x(1@92r60, 1@65), \(minutes)@82r100, 4@55) cd10",
          "Low-cadence minutes, then tempo at a quick cadence.")
  } + [
    Entry("torque-tempo-20", "Torque and Fast Tempo 20", .torque, "wu15 4x(1@92r60, 2@65) 20@82r100 cd10",
          "Four torque minutes, then twenty minutes of tempo at 100 rpm."),
    Entry("torque-long-2x2x10", "Long Torque 2×(2×10)", .torque, "wu15 2x(2x(10@85r60, 4@65r90), 6@55) cd10",
          "Four long low-cadence blocks in two sets."),
    Entry("torque-sprint-1", "Torque and Seated Sprints", .torque, "wu15 4x(1@95r60, 15s@!180r100, 4@55) cd10",
          "A torque minute straight into a seated sprint."),
    Entry("torque-sprint-5", "Long Torque and Seated Sprints", .torque, "wu15 3x(5@85r60, 15s@!180r100, 5@55) cd10",
          "Five low-cadence minutes, then a seated sprint."),
    Entry("torque-max-2x3", "Max Torque 2×3", .torque, "wu15 2x(3x(20s@!150r60, 4@55), 5@55) cd10",
          "Twenty seconds as hard as you can at 60 rpm."),
    Entry("torque-max-15-20", "Max Torque 15s and 20s", .torque, "wu15 4x(15s@!160r60, 3@55) 5@60 4x(20s@!150r60, 4@55) cd10",
          "Short, maximal low-cadence efforts."),
    Entry("torque-switch-5x5", "Torque to Threshold 5×5", .torque, "wu15 5x(3@88r60, 2@98r100, 3@55) cd10",
          "Three minutes grinding, then two minutes at threshold at a high cadence."),
    Entry("torque-rpm-mix", "Cadence Mix", .torque, "wu15 3x(2@85r60, 2@85r80, 2@85r100, 2@85r110, 4@55) cd10",
          "The same power at four cadences."),
    Entry("torque-tempo-lowcad-3x8", "Low-Cadence Tempo 3×8", .torque, "wu15 3x(8@84r70, 4@60) cd10",
          "Tempo at 70 rpm."),
    Entry("torque-tempo-lowcad-5x5", "Low-Cadence Tempo 5×5", .torque, "wu15 5x(5@84r70, 3@60) cd10",
          "Shorter tempo reps at 70 rpm."),
    Entry("torque-long-ride", "Long Ride with Torque and Sprints", .torque, "wu15 3x(5@85r60, 3@65) 75@68 6x(10s@!180, 3@65) cd10",
          "Torque sets fresh, a long stretch of zone 2, sprints at the end.", longRide: true),
  ]

  // MARK: - Fitness tests

  /// One-minute steps of 6% from half of FTP; the ride ends when the rider can't hold the step.
  static let rampSteps = (0...16).map { "1@\(50 + $0 * 6)" }.joined(separator: " ")

  static let tests: [Entry] = [
    Entry("test-ramp", "Ramp Test", .test, "wu5 \(rampSteps) cd10",
          "Steps get harder every minute until you can't hold them. FTP is 75% of your best minute.", test: .ramp),
    Entry("test-ftp20", "20-Minute FTP Test", .test, "wu20 3x(10s@140, 1@60) 5@60 20@!100 cd10",
          "Twenty minutes as hard as you can hold, evenly paced. FTP is 93% of it.", test: .ftp20),
    Entry("test-cp", "Critical Power Test", .test, "wu20 3x(10s@140, 1@60) 5@60 3@!118 20@55 12@!104 cd10",
          "Three minutes and twelve minutes all out. Your critical power comes from the two, and FTP from that.",
          test: .criticalPower),
    Entry("test-anaerobic", "Anaerobic Test", .test,
          "wu20 3x(10s@140, 1@60) 5@60 20s@!180 5@50 20s@!180 8@50 1@!140 15@55 5@!115 cd10",
          "Your best 20 seconds, 1 minute and 5 minutes in one ride.", test: .anaerobic),
    Entry("test-durability", "Aerobic Durability Test", .test,
          "wu20 5@60 12@!102 10@55 50@70 3x(5@105, 5@60) 30@70 12@!100 cd10",
          "Twelve minutes all out fresh, and again after two hours that include threshold work: how much you keep when tired.",
          test: .aerobicDurability, longRide: true),
    Entry("test-anaerobic-durability", "Anaerobic Durability Test", .test,
          "wu20 3x(20s@!180, 4@55) 90@68 3x(20s@!170, 4@55) cd10",
          "Short sprints fresh and after ninety minutes: how much punch you keep.", test: .anaerobicDurability),
    Entry("test-warmup", "Race and Test Warm-Up", .test, "wu10 5@75 3@90 2@60 3x(10s@140, 50s@60) 2@105 cd5",
          "A full warm-up before a race or a test.", test: .warmup),
  ]
}
