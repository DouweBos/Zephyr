import Foundation
import Testing
@testable import ZephyrKit

/// Workout files read into the rider's own workouts: Zwift, ERG, MRC and FIT, from fixtures written for these tests
/// (`Fixtures/WorkoutImport`, the FIT ones by its `make-fit.py`).
struct WorkoutImportTests {
  init() { TestCatalog.load() }

  static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Fixtures/WorkoutImport")
  let context = WorkoutImportContext(ftp: 250, maxHeartRate: 190, thresholdHeartRate: 170)

  private func read(_ name: String, context: WorkoutImportContext? = nil) throws -> WorkoutImport {
    try WorkoutImporter.read(Data(contentsOf: Self.folder.appendingPathComponent(name)), fileName: name,
                             context: context ?? self.context)
  }

  private func error(_ name: String, data: Data? = nil) throws -> WorkoutImportError {
    let bytes = try data ?? Data(contentsOf: Self.folder.appendingPathComponent(name))
    do {
      _ = try WorkoutImporter.read(bytes, fileName: name, context: context)
    } catch let error as WorkoutImportError {
      return error
    }
    Issue.record("\(name) imported")
    return .noSteps(fileName: name)
  }

  @Test func aZwiftWorkoutKeepsEveryBlock() throws {
    let imported = try read("every-block.zwo")
    #expect(imported.format == .zwo && imported.name == "Every block & more")
    #expect(imported.description == "Over-unders, a ramp, free riding and a sprint.")
    #expect(imported.notation == "wu10@25-75 5@88r90{Settle in, find your rhythm}{60s:One minute down} "
      + "5x(1@120r100{5s:Go}, 1@50r85{5s:Easy}) ramp4@60-90 3@95 2@70-80 10@~60 20s@!170 cd8@75-40")
    #expect(imported.notes == [
      "Block 1's cadence wasn't kept: ramps carry no cadence in Zephyr.",
      "Block 2 had 1 message timed past its end, not kept.",
      "Block 3's 1 message after the first interval wasn't kept; the first interval's show every rep.",
      "Block 9 (<Unknown>) isn't a block Zephyr knows, so it was skipped.",
      "Block 10 (<SteadyState>) has no duration, so it was skipped."
    ])
    let steps = imported.steps
    #expect(steps.reduce(0) { $0 + $1.durationSec } == 600 + 300 + 600 + 240 + 180 + 120 + 600 + 20 + 480)
    #expect(steps.contains { $0.freeRide } && steps.contains { $0.allOut && $0.durationSec == 20 })
    let template = try #require(imported.customWorkout().template)
    #expect(template.isCustom && template.name == "Every block & more")
  }

  @Test func spelledOutSetsFoldIntoRepeats() throws {
    #expect(try read("spelled-out.zwo").notation == "3x(3@105, 2@50) 10@65")
    #expect(try read("sweet-spot.mrc").notation == "5@50 5@60 3x(270s@90, 30s@120, 3@55) 5@45")
  }

  @Test func zwoWrittenByZephyrReadsBackTheSame() throws {
    let custom = CustomWorkout(name: "Round trip", notation: "wu10@45-70 10@~60r85{Ride as you like} 3x(4@110{Go}, 3@50) cd8@65-40")
    let template = try #require(custom.template)
    let xml = ZwoWriter.xml(for: template, ftp: 250)
    let imported = try WorkoutImporter.read(Data(xml.utf8), fileName: "Custom-Round-trip.zwo", context: context)
    let back = try #require(imported.customWorkout().template)
    #expect(imported.name == "Round trip" && imported.notes.isEmpty)
    #expect(back.durationSec(for: .indoor) == template.durationSec(for: .indoor))
    #expect(abs(back.tss(for: .indoor) - template.tss(for: .indoor)) < 0.01)
    #expect(imported.notation == "wu10@45-70 10@~60r85{Ride as you like} 3x(4@110{Go}, 3@50) cd8@65-40")
  }

  @Test func ergAndMrcFilesTurnPointsIntoSteps() throws {
    let erg = try read("ramp-and-fours.erg")
    #expect(erg.format == .erg && erg.name == "Ramp and fours" && erg.description == "Four by four with a ramp in")
    // Watts against the file's FTP (250), not the rider's; the first rep carries the course text so it stands apart.
    #expect(erg.notation == "wu10@40-70 4@110{First interval, settle in}{30s:Hold it} 3@50 3x(4@110, 3@50) 10@60 cd5@60-40")
    #expect(erg.notes == ["1 message was timed after the workout ends, not kept."])
    #expect(try read("ramp-and-fours.erg", context: WorkoutImportContext(ftp: 300)).notation == erg.notation)

    let noFTP = try read("seconds-no-ftp.erg", context: WorkoutImportContext(ftp: 300))
    #expect(noFTP.notation == "5@50 30s@100 270s@50" && noFTP.name == "seconds-no-ftp")
    #expect(noFTP.notes == ["The file gives no FTP, so its watts were read against yours (300 W)."])
    #expect(try read("seconds.mrc").notation == "90s@55 45s@105")
  }

  @Test func fitWorkoutsMapEveryTarget() throws {
    let imported = try read("intervals.fit")
    #expect(imported.format == .fit && imported.name == "FIT over-unders")
    #expect(imported.description == "Tempo, over-unders, then riding by feel and heart rate.")
    #expect(imported.notation == "10@56-75 5@88-92r90{Tempo. Smooth} 4x(4@120-124{Over}, 3@~50) 5@~60r100 "
      + "10@~65{Heart rate zone 2} 5@~65{Heart rate 140–150 bpm} 4@76-90 5@40-60{Easy spin}")
    #expect(imported.notes == [
      "Step 6 runs until you press lap; it's 5 min here.",
      "Step 7 has a heart-rate target; it's a free ride at an expected 65%.",
      "Step 8 has a heart-rate target; it's a free ride at an expected 65%.",
      "Step 9 is 2.0 km, timed at 30 km/h: 4 min here."
    ])
    // Watts plus 1000 follow the rider's FTP: 300 W is 100% at 300.
    #expect(try read("intervals.fit", context: WorkoutImportContext(ftp: 300)).notation.contains("4x(4@100-103{Over}"))
  }

  @Test func fitRepeatsNestAndBigEndianDefinitionsRead() throws {
    let imported = try read("nested.fit")
    // A time step with no target after the repeats: a cool-down ridden free at 55%.
    #expect(imported.notation == "5@50-60 2x(3x(30s@120, 30s@50), 2@60) 5x(1@90, 1@60) 5@~55")
    #expect(imported.notes == [
      "Step 9 repeats for 10 min: 5 times here.",
      "Step 11 repeats steps that aren't there, so it was skipped."
    ])
    #expect(imported.description.isEmpty && imported.name == "Nested sets")
  }

  @Test func importedWorkoutsOpenInTheBuilderAndRideLikeBuiltOnes() throws {
    for name in ["every-block.zwo", "ramp-and-fours.erg", "sweet-spot.mrc", "intervals.fit", "nested.fit"] {
      let imported = try read(name)
      let workout = imported.customWorkout(name: "  Renamed  ", notes: "Mine now")
      #expect(workout.name == "Renamed" && workout.notes == "Mine now" && CustomWorkout.isCustom(workout.id))
      let template = try #require(workout.template, "\(name)")
      let blocks = try WorkoutBlock.blocks(from: workout.notation)
      #expect(blocks.reduce(0) { $0 + $1.totalSec } == template.durationSec(for: .indoor), "\(name)")
      #expect(template.tss(for: .indoor) > 0)
    }
  }

  @Test func badFilesSayWhatsWrong() throws {
    #expect(try error("route.gpx", data: Data("<gpx/>".utf8)) == .unsupported(fileName: "route.gpx"))
    #expect(try error("broken.zwo") == .unreadable(fileName: "broken.zwo", format: .zwo, reason: "its XML is broken at line 6"))
    #expect(try error("empty.zwo") == .noSteps(fileName: "empty.zwo"))
    #expect(try error("running.zwo") == .notCycling(fileName: "running.zwo", sport: "running"))
    #expect(try error("running.fit") == .notCycling(fileName: "running.fit", sport: "running"))
    #expect(try error("backwards.erg") == .unreadable(fileName: "backwards.erg", format: .erg, reason: "its times go backwards at line 8"))
    #expect(try error("not-numbers.mrc") == .unreadable(fileName: "not-numbers.mrc", format: .mrc,
                                                        reason: "line 6 isn't a time and a target"))
    #expect(try error("no-data.erg") == .unreadable(fileName: "no-data.erg", format: .erg, reason: "it has no [COURSE DATA] section"))
    let fit = try Data(contentsOf: Self.folder.appendingPathComponent("intervals.fit"))
    var damaged = fit
    damaged[40] ^= 0xFF
    #expect(try error("damaged.fit", data: damaged) == .unreadable(fileName: "damaged.fit", format: .fit,
                                                                   reason: "it's damaged (its checksum doesn't match)"))
    #expect(try error("short.fit", data: fit.prefix(200)) == .unreadable(fileName: "short.fit", format: .fit, reason: "it ends early"))
    let ride = Activity(id: "ride", source: .zephyr, name: "Ride", sport: .virtualRide, startDate: .now, durationSec: 60,
                        distanceM: nil, elevationM: nil, avgPower: 200, normalizedPower: nil, avgHeartRate: nil,
                        maxHeartRate: nil, avgCadence: nil)
    #expect(try error("ride.fit", data: FITEncoder.encode(ride)) == .notAWorkout(fileName: "ride.fit"))
    #expect(WorkoutImportError.noSteps(fileName: "x.zwo").errorDescription == "“x.zwo” has no steps to ride.")
  }

  @Test func filesAreKnownByContentWhenTheExtensionSaysNothing() throws {
    let zwo = try Data(contentsOf: Self.folder.appendingPathComponent("spelled-out.zwo"))
    #expect(try WorkoutImporter.read(zwo, fileName: "download", context: context).format == .zwo)
    let fit = try Data(contentsOf: Self.folder.appendingPathComponent("nested.fit"))
    #expect(try WorkoutImporter.read(fit, fileName: "download.bin", context: context).format == .fit)
  }
}
