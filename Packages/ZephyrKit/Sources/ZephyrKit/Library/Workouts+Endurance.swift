import Foundation

extension WorkoutLibrary {
  // MARK: - Recovery and endurance

  static let recovery: [Entry] = [30, 40, 45, 50, 60, 75].map { minutes in
    Entry("rec-\(minutes)", "Easy Spin \(minutes)", .recovery, "wu5 \(minutes - 10)@50r90 cd5",
          "Very easy, high cadence. Flushes the legs without adding fatigue.", family: "rec")
  }

  static let endurance: [Entry] = [45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 270, 300].map { minutes in
    Entry("end-\(minutes)", "Endurance \(minutes)", .endurance, "wu10 \(minutes - 15)@68 cd5",
          "Steady zone 2. The foundation everything else is built on.", family: "end")
  } + [60, 90, 120].map { minutes in
    Entry("end-cad-\(minutes)", "Cadence Builder \(minutes)", .endurance,
          "wu10 \((minutes - 35) / 2)@66 5x(1@66r110, 2@66) \(minutes - 35 - (minutes - 35) / 2)@66 cd10",
          "Endurance with high-cadence spells to smooth out your pedal stroke.", family: "end-cad")
  } + [90, 120, 150, 180].map { minutes in
    Entry("end-burst-\(minutes)", "Endurance with Bursts \(minutes)", .endurance,
          "wu10 \(minutes - 45)@68 6x(15s@150, 285s@65) cd5",
          "Zone 2 with short punchy efforts to keep the top end awake.", family: "end-burst")
  } + [120, 150, 180, 240].map { minutes in
    Entry("end-tempo-finish-\(minutes)", "Long Ride, Tempo Finish \(minutes)", .endurance,
          "wu10 \(minutes - 35)@67 20@80 cd5",
          "Long endurance ride with tempo on tired legs at the end: fatigue resistance.", family: "end-tempo-finish")
  } + [90, 120, 150, 180].map { minutes in
    Entry("end-hills-\(minutes)", "Hilly Endurance \(minutes)", .endurance,
          "wu10 4x(\((minutes - 15) / 4 - 6)@66, 6@78r75) cd5",
          "Zone 2 with steady climbs at tempo, seated and controlled.", family: "end-hills")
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
          "Endurance ride broken up by tempo blocks.", family: "tempo-blocks")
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
}
