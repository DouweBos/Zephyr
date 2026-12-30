import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for draft previews, which the workout player's templates still compute in Swift. The import and export
/// goldens (workouts/import, workouts/export) are frozen: reading and writing workout files is the backend's.
struct WorkoutFilesGoldenTests {
  init() { TestCatalog.load() }

  @Test func previews() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E_71E3)
    var notations = ["wu10 5x(3@115, 3@50) cd8", "wu10 13x(30s@125, 30s@50) cd8", "wu10 ramp20@90-110 cd5", "45@52", "",
                     "nonsense", "wu20@50-110 40@~95 cd10", "wu10 4x(8@88r60, 4@55) cd8", "10@!130 5@50"]
    let tokens = ["wu10", "wu5@40-75", "cd8", "cd5@70-40", "ramp10@60-110", "10@65", "20@90", "3@115", "30s@125", "15s@!200",
                  "5@~60", "4@105r95", "2@95{Under}", "1@50", "45s@110r100"]
    while notations.count < 150 {
      var parts: [String] = []
      for _ in 0..<rng.int(1...6) {
        let t = rng.pick(tokens)
        parts.append(rng.chance(0.3) ? "\(rng.int(2...8))x(\(t), \(rng.pick(["1@50", "30s@50", "3@55"])))" : t)
      }
      notations.append(parts.joined(separator: " "))
    }
    for (k, notation) in notations.enumerated() {
      let variant: RideVariant = k % 4 == 3 ? .outdoor : .indoor
      let workout = CustomWorkout(id: "custom-preview-\(k)", name: k % 5 == 0 ? "" : "Draft \(k)", notation: notation,
                                  notes: k % 3 == 0 ? "" : "Notes", updatedAt: Date(timeIntervalSince1970: 0))
      let output: AnyEncodable = workout.template.map { t in
        AnyEncodable(goldenObject([
          "template": t, "category": t.category, "kindTitle": t.kindTitle, "durationSec": t.durationSec(for: variant),
          "intensityFactor": t.intensityFactor(for: variant), "tss": t.tss(for: variant), "peakTarget": t.peakTarget,
          "zoneSeconds": t.zoneSeconds(for: variant), "steps": t.steps(for: variant),
        ]))
      } ?? AnyEncodable(goldenObject(["none": true]))
      cases.append(Golden.Case("draft \(k)", input: goldenObject(["workout": workout, "variant": variant]), output: output))
    }
    try Golden.check("workouts/preview", cases)
  }
}

