import Foundation

extension WorkoutLibrary {
  // MARK: - Anaerobic and sprints

  static let anaerobic: [Entry] = [
    (8, "1", "2"), (10, "45s", "2"), (6, "90s", "3"), (5, "2", "4"), (12, "30s", "90s"), (8, "75s", "3"), (10, "1", "3"), (6, "1", "2"),
  ].map { sets, on, off in
    Entry("ana-\(sets)x\(on)", "Anaerobic \(sets)×\(on)", .anaerobic,
          "wu15 \(sets)x(\(on)@130-140, \(off)@45) cd10",
          "Above VO2max: builds the power to bridge gaps and attack.")
  } + [
    Entry("ana-3015-2x8", "Anaerobic 2×(8×30/15)", .anaerobic, "wu15 2x(8x(30s@145, 15s@40), 8@50) cd10",
          "Repeated hard efforts with barely any recovery."),
    Entry("ana-attacks", "Attack Simulation", .anaerobic, "wu15 6x(20s@!170, 4@85, 4@55) cd10",
          "Attack, hold tempo, recover: race-like."),
    Entry("ana-hill-sprints", "Hill Repeats 8×1", .anaerobic, "wu15 8x(1@135r75, 3@50) cd10",
          "Short steep climbs, full gas."),
    Entry("ana-tabata", "Tabata Sets 3×8", .anaerobic, "wu15 3x(8x(20s@!170, 10s@40), 6@50) cd10",
          "Very short, very hard."),
    Entry("ana-pyramid", "Anaerobic Pyramid", .anaerobic, "wu15 30s@150 2@50 1@135 3@50 90s@128 4@50 1@135 3@50 30s@150 cd10",
          "Short efforts building and descending."),
    Entry("ana-capacity-4x3", "Anaerobic Capacity 4×3", .anaerobic, "wu15 4x(3@121-125, 6@50) cd10",
          "Long anaerobic efforts that stretch your tolerance."),
    Entry("ana-microbursts", "Microbursts 3×(10×15/15)", .anaerobic, "wu15 3x(10x(15s@150, 15s@50), 5@55) cd10",
          "Rapid-fire efforts that train recovery between surges."),
    Entry("ana-bridge", "Bridge the Gap", .anaerobic, "wu15 5x(45s@140, 3@90, 3@50) cd10",
          "Close a gap, then sit in at tempo."),
  ]

  static let sprint: [Entry] = [
    (6, "10s", "3"), (8, "10s", "4"), (6, "15s", "4"), (8, "15s", "5"), (6, "20s", "5"), (10, "8s", "3"), (5, "30s", "8"), (12, "6s", "2"),
  ].map { sets, on, off in
    Entry("spr-\(sets)x\(on)", "Sprints \(sets)×\(on)", .sprint,
          "wu15 \(sets)x(\(on)@!200, \(off)@50) 15@65 cd10",
          "Maximal sprints, fully recovered between. Quality over quantity.")
  } + [
    Entry("spr-standing-starts", "Standing Starts", .sprint, "wu15 8x(12s@!220r60, 4@50) 10@65 cd10",
          "From almost stopped, big gear, as hard as you can."),
    Entry("spr-high-cadence", "Spin-Up Sprints", .sprint, "wu15 8x(15s@!180r120, 4@50) 10@65 cd10",
          "Light-gear sprints for leg speed."),
    Entry("spr-leadout", "Lead-Out Sprints", .sprint, "wu15 6x(1@105, 15s@!200, 5@50) 10@65 cd10",
          "Sprint off a fast lead-out, like the end of a race."),
    Entry("spr-endurance", "Endurance with Sprints 90", .sprint, "wu15 20@68 6x(10s@!200, 4@65) 21@68 cd10",
          "A zone-2 ride with sprints sprinkled in."),
    Entry("spr-endurance-120", "Endurance with Sprints 120", .sprint, "wu15 30@68 8x(12s@!200, 4@65) 37@68 cd10",
          "Longer endurance ride with fresh-legs sprints."),
    Entry("spr-tempo-finish", "Sprint After Tempo", .sprint, "wu15 3x(8@82, 15s@!190, 5@50) cd10",
          "Sprint on tired legs at the end of a tempo block."),
    Entry("spr-ladder", "Sprint Ladder", .sprint, "wu15 6s@!220 3@50 10s@!210 3@50 15s@!200 4@50 20s@!190 5@50 30s@!170 8@50 cd10",
          "Growing sprints, from a jump to a long kick."),
  ]
}

extension Double {
  var clean: String { self == rounded() ? String(Int(self)) : String(self) }
}
