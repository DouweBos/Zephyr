import Foundation

/// Every structured ride Zephyr can plan, written in `WorkoutNotation`. Each one has an indoor (ERG) and an outdoor variant.
public enum WorkoutLibrary {
  struct Entry {
    let id: String
    let name: String
    let category: WorkoutCategory
    let notation: String
    let summary: String

    init(_ id: String, _ name: String, _ category: WorkoutCategory, _ notation: String, _ summary: String) {
      self.id = id
      self.name = name
      self.category = category
      self.notation = notation
      self.summary = summary
    }
  }

  public static let all: [WorkoutTemplate] = entries.compactMap { entry in
    guard let steps = try? WorkoutNotation.parse(entry.notation) else {
      assertionFailure("Bad notation for \(entry.id): \(entry.notation)")
      return nil
    }
    return WorkoutTemplate(id: entry.id, name: entry.name, category: entry.category, summary: entry.summary, steps: steps)
  }

  private static let byID: [String: WorkoutTemplate] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

  public static func template(id: String) -> WorkoutTemplate? { byID[id] }

  public static func templates(in category: WorkoutCategory) -> [WorkoutTemplate] {
    all.filter { $0.category == category }
  }

  static var entries: [Entry] {
    recovery + endurance + tempo + sweetSpot + threshold + vo2max + anaerobic + sprint
  }

  // MARK: - Recovery and endurance

  static let recovery: [Entry] = [30, 40, 45, 50, 60, 75].map { minutes in
    Entry("rec-\(minutes)", "Easy Spin \(minutes)", .recovery, "wu5 \(minutes - 10)@50r90 cd5",
          "Very easy, high cadence. Flushes the legs without adding fatigue.")
  }

  static let endurance: [Entry] = [45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 270, 300].map { minutes in
    Entry("end-\(minutes)", "Endurance \(minutes)", .endurance, "wu10 \(minutes - 15)@68 cd5",
          "Steady zone 2. The foundation everything else is built on.")
  } + [60, 90, 120].map { minutes in
    Entry("end-cad-\(minutes)", "Cadence Builder \(minutes)", .endurance,
          "wu10 \((minutes - 35) / 2)@66 5x(1@66r110, 2@66) \(minutes - 35 - (minutes - 35) / 2)@66 cd10",
          "Endurance with high-cadence spells to smooth out your pedal stroke.")
  } + [90, 120, 150, 180].map { minutes in
    Entry("end-burst-\(minutes)", "Endurance with Bursts \(minutes)", .endurance,
          "wu10 \(minutes - 45)@68 6x(15s@150, 285s@65) cd5",
          "Zone 2 with short punchy efforts to keep the top end awake.")
  } + [120, 150, 180, 240].map { minutes in
    Entry("end-tempo-finish-\(minutes)", "Long Ride, Tempo Finish \(minutes)", .endurance,
          "wu10 \(minutes - 35)@67 20@80 cd5",
          "Long endurance ride with tempo on tired legs at the end: fatigue resistance.")
  } + [90, 120, 150, 180].map { minutes in
    Entry("end-hills-\(minutes)", "Hilly Endurance \(minutes)", .endurance,
          "wu10 4x(\((minutes - 15) / 4 - 6)@66, 6@78r75) cd5",
          "Zone 2 with steady climbs at tempo, seated and controlled.")
  } + [
    Entry("rec-openers-45", "Openers 45", .recovery, "wu10 20@55 3x(1@105, 2@50) cd6",
          "Easy with a few short efforts to wake the legs up before a big day."),
    Entry("rec-openers-60", "Openers 60", .recovery, "wu10 30@58 4x(30s@130, 150s@50) cd10",
          "Pre-ride openers: short, sharp, then easy."),
    Entry("rec-spin-ups", "Spin-Ups 40", .recovery, "wu5 6x(1@55r120, 3@50) 6@50 cd5",
          "Easy spinning with cadence spin-ups."),
  ]

  // MARK: - Tempo and sweet spot

  static let tempo: [Entry] = [
    (2, 15, 5), (2, 20, 5), (3, 15, 5), (2, 25, 5), (3, 20, 5), (2, 30, 5), (4, 15, 4), (1, 45, 0), (1, 60, 0), (3, 25, 5), (2, 40, 5), (4, 20, 5),
  ].map { sets, minutes, rest in
    Entry("tempo-\(sets)x\(minutes)", "Tempo \(sets)×\(minutes)", .tempo,
          rest > 0 ? "wu12 \(sets)x(\(minutes)@78-84, \(rest)@55) cd8" : "wu12 \(minutes)@78-84 cd8",
          "Sustained zone 3: steady, comfortably hard, builds aerobic power.")
  } + [90, 120].map { minutes in
    Entry("tempo-blocks-\(minutes)", "Tempo Blocks \(minutes)", .tempo,
          "wu10 3x(\((minutes - 15) / 3 - 10)@68, 10@82) cd5",
          "Endurance ride broken up by tempo blocks.")
  } + [
    Entry("tempo-surge-3x15", "Tempo with Surges 3×15", .tempo, "wu12 3x(4x(3@82, 45s@105), 5@55) cd8",
          "Tempo with short surges over threshold, like riding in a group."),
    Entry("tempo-lowcad-3x12", "Low-Cadence Tempo 3×12", .tempo, "wu12 3x(12@80-85r65, 5@55) cd8",
          "Big-gear tempo for muscular endurance on climbs."),
  ]

  static let sweetSpot: [Entry] = [
    (3, 10, 5), (2, 15, 5), (3, 12, 4), (2, 20, 5), (3, 15, 5), (4, 10, 4), (4, 12, 4), (3, 20, 5), (2, 30, 6),
    (5, 8, 3), (4, 15, 5), (1, 40, 0), (6, 8, 3), (3, 18, 5), (2, 25, 5), (5, 10, 3), (2, 35, 5), (3, 25, 5), (4, 20, 5),
  ].map { sets, minutes, rest in
    Entry("ss-\(sets)x\(minutes)", "Sweet Spot \(sets)×\(minutes)", .sweetSpot,
          rest > 0 ? "wu12 \(sets)x(\(minutes)@88-93, \(rest)@55) cd8" : "wu12 \(minutes)@88-93 cd8",
          "Just below threshold: lots of training effect for the fatigue it costs.")
  } + [
    Entry("ss-overunder-3x9", "Sweet Spot Over-Unders 3×9", .sweetSpot, "wu12 3x(3x(2@90, 1@103), 5@55) cd8",
          "Sweet spot with surges over threshold to teach clearing lactate."),
    Entry("ss-climb-2x20", "Seated Climb 2×20", .sweetSpot, "wu12 2x(20@88-92r70, 6@55) cd8",
          "Sweet spot at climbing cadence, seated and steady."),
    Entry("ss-ramp-3x12", "Sweet Spot Ramps 3×12", .sweetSpot, "wu12 3x(4@86, 4@90, 4@94, 4@55) cd8",
          "Each interval steps up through the sweet spot range."),
    Entry("ss-long-2x40", "Long Sweet Spot 2×40", .sweetSpot, "wu15 2x(40@85-88, 8@55) cd10",
          "Long, steady sweet spot for climbers and time-trialists."),
  ]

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
          "wu15 \(sets)x(\(minutes)@112-118, \(rest)@50) cd10",
          "Hard intervals that push your aerobic ceiling. Breathe hard, stay smooth.")
  } + [
    Entry("vo2-3010-3x10", "30/30s 3×10", .vo2max, "wu15 3x(10x(30s@125, 30s@55), 5@50) cd10",
          "Short on/off efforts that pile up time near VO2max."),
    Entry("vo2-4020-3x8", "40/20s 3×8", .vo2max, "wu15 3x(8x(40s@120, 20s@50), 6@50) cd10",
          "Ronnestad-style efforts with short recoveries."),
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
    Entry("ana-attacks", "Attack Simulation", .anaerobic, "wu15 6x(20s@170, 4@85, 4@55) cd10",
          "Attack, hold tempo, recover: race-like."),
    Entry("ana-hill-sprints", "Hill Repeats 8×1", .anaerobic, "wu15 8x(1@135r75, 3@50) cd10",
          "Short steep climbs, full gas."),
    Entry("ana-tabata", "Tabata Sets 3×8", .anaerobic, "wu15 3x(8x(20s@170, 10s@40), 6@50) cd10",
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
    (6, "10s", "3"), (8, "10s", "4"), (6, "15s", "4"), (8, "15s", "5"), (6, "20s", "5"), (10, "8s", "3"), (5, "30s", "6"), (12, "6s", "2"),
  ].map { sets, on, off in
    Entry("spr-\(sets)x\(on)", "Sprints \(sets)×\(on)", .sprint,
          "wu15 \(sets)x(\(on)@200, \(off)@50) 15@65 cd10",
          "Maximal sprints, fully recovered between. Quality over quantity.")
  } + [
    Entry("spr-standing-starts", "Standing Starts", .sprint, "wu15 8x(12s@220r60, 4@50) 10@65 cd10",
          "From almost stopped, big gear, as hard as you can."),
    Entry("spr-high-cadence", "Spin-Up Sprints", .sprint, "wu15 8x(15s@180r120, 4@50) 10@65 cd10",
          "Light-gear sprints for leg speed."),
    Entry("spr-leadout", "Lead-Out Sprints", .sprint, "wu15 6x(1@105, 15s@200, 5@50) 10@65 cd10",
          "Sprint off a fast lead-out, like the end of a race."),
    Entry("spr-endurance", "Endurance with Sprints 90", .sprint, "wu15 20@68 6x(10s@200, 4@65) 21@68 cd10",
          "A zone-2 ride with sprints sprinkled in."),
    Entry("spr-endurance-120", "Endurance with Sprints 120", .sprint, "wu15 30@68 8x(12s@200, 4@65) 37@68 cd10",
          "Longer endurance ride with fresh-legs sprints."),
    Entry("spr-tempo-finish", "Sprint After Tempo", .sprint, "wu15 3x(8@82, 15s@190, 5@50) cd10",
          "Sprint on tired legs at the end of a tempo block."),
    Entry("spr-ladder", "Sprint Ladder", .sprint, "wu15 6s@220 3@50 10s@210 3@50 15s@200 4@50 20s@190 5@50 30s@170 6@50 cd10",
          "Growing sprints, from a jump to a long kick."),
  ]
}

private extension Double {
  var clean: String { self == rounded() ? String(Int(self)) : String(self) }
}
