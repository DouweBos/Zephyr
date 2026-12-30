import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for workout files: every import fixture and seeded .zwo, .erg, .mrc and .fit files read to notation or the
/// refusal they raise; .zwo export and its round trip; planned workouts for delivery and the ledger; draft previews.
struct WorkoutFilesGoldenTests {
  init() { TestCatalog.load() }

  struct ContextInput: Encodable {
    let ftp: Double
    let maxHeartRate: Int
    let thresholdHeartRate: Double

    init(_ c: WorkoutImportContext) {
      ftp = c.ftp
      maxHeartRate = c.maxHeartRate
      thresholdHeartRate = c.thresholdHeartRate
    }
  }

  struct ImportInput: Encodable {
    let fileName: String
    /// A file in `Packages/ZephyrKit/Tests/Fixtures/WorkoutImport/`; else `text` or `base64` holds the bytes.
    let fixture: String?
    let text: String?
    let base64: String?
    let context: ContextInput
  }

  struct ImportFacts: Encodable {
    let format: String
    let fileName: String
    let name: String
    let description: String
    let notation: String
    let notes: [String]
    let adjustedOpenSteps: Bool
    let steps: [WorkoutStep]
    let category: WorkoutCategory?
    let kindTitle: String?
    let indoorSec: Int?
    let tss: Double?
  }

  struct ErrorFacts: Encodable {
    let kind: String
    let fileName: String
    let format: String?
    let reason: String?
    let sport: String?
    let message: String
  }

  static func outcome(_ data: Data, fileName: String, context: WorkoutImportContext) -> AnyEncodable {
    do {
      let imported = try WorkoutImporter.read(data, fileName: fileName, context: context)
      let template = imported.customWorkout(id: "custom-golden").template
      return AnyEncodable(ImportFacts(
        format: imported.format.rawValue, fileName: imported.fileName, name: imported.name, description: imported.description,
        notation: imported.notation, notes: imported.notes, adjustedOpenSteps: imported.adjustedOpenSteps, steps: imported.steps,
        category: template?.category, kindTitle: template?.kindTitle, indoorSec: template?.durationSec(for: .indoor),
        tss: template?.tss(for: .indoor)))
    } catch let error as WorkoutImportError {
      let facts: ErrorFacts = switch error {
      case .unsupported(let file): ErrorFacts(kind: "unsupported", fileName: file, format: nil, reason: nil, sport: nil,
                                              message: error.errorDescription!)
      case .unreadable(let file, let format, let reason):
        ErrorFacts(kind: "unreadable", fileName: file, format: format.rawValue, reason: reason, sport: nil, message: error.errorDescription!)
      case .notCycling(let file, let sport):
        ErrorFacts(kind: "notCycling", fileName: file, format: nil, reason: nil, sport: sport, message: error.errorDescription!)
      case .notAWorkout(let file): ErrorFacts(kind: "notAWorkout", fileName: file, format: nil, reason: nil, sport: nil,
                                              message: error.errorDescription!)
      case .noSteps(let file): ErrorFacts(kind: "noSteps", fileName: file, format: nil, reason: nil, sport: nil,
                                          message: error.errorDescription!)
      }
      return AnyEncodable(goldenObject(["error": facts]))
    } catch {
      return AnyEncodable(goldenObject(["error": "\(error)"]))
    }
  }

  @Test func imports() throws {
    let standard = WorkoutImportContext(ftp: 250, maxHeartRate: 190, thresholdHeartRate: 170)
    let contexts = [standard, WorkoutImportContext(ftp: 300), WorkoutImportContext(ftp: 0, maxHeartRate: 200)]
    var cases: [Golden.Case] = []
    func add(_ name: String, _ fileName: String, fixture: String? = nil, text: String? = nil, data: Data? = nil,
             context: WorkoutImportContext = standard) {
      let bytes = data ?? text.map { Data($0.utf8) }
        ?? (try! Data(contentsOf: WorkoutImportTests.folder.appendingPathComponent(fixture!)))
      let input = ImportInput(fileName: fileName, fixture: fixture, text: data == nil ? text : nil,
                              base64: data?.base64EncodedString(), context: ContextInput(context))
      cases.append(Golden.Case(name, input: input, output: Self.outcome(bytes, fileName: fileName, context: context)))
    }
    let fixtures = try FileManager.default.contentsOfDirectory(atPath: WorkoutImportTests.folder.path)
      .filter { !$0.hasSuffix(".py") }.sorted()
    for file in fixtures {
      for (k, context) in contexts.enumerated() { add("fixture \(file) \(k)", file, fixture: file, context: context) }
      add("fixture \(file) renamed", "download", fixture: file)
    }
    let fit = try Data(contentsOf: WorkoutImportTests.folder.appendingPathComponent("intervals.fit"))
    var damaged = fit
    damaged[40] ^= 0xFF
    add("damaged fit", "damaged.fit", data: damaged)
    add("short fit", "short.fit", data: fit.prefix(200))
    add("not fit", "x.fit", data: Data("hello there, not a fit".utf8))
    var noHeaderCRC = fit
    noHeaderCRC[12] = 0
    noHeaderCRC[13] = 0
    add("zero header crc", "zero.fit", data: noHeaderCRC)
    let ride = Activity(id: "ride", source: .zephyr, name: "Ride", sport: .virtualRide, startDate: Date(timeIntervalSince1970: 1_798_416_000),
                        durationSec: 60, avgPower: 200)
    add("recorded ride", "ride.fit", data: FITEncoder.encode(ride))
    add("gpx", "route.gpx", text: "<gpx/>")
    add("no extension unknown", "notes", text: "just some text")
    for name in ["a.b.zwo", ".zwo", "file.", "Spaced name .ERG", "dir/a.MRC", "a.zwo/", "Ramp test.mrc", "  padded  .zwo"] {
      add("file name \(name)", name, text: name.lowercased().contains("rg") || name.lowercased().contains("mrc")
        ? "[COURSE HEADER]\nMINUTES PERCENT\n[END COURSE HEADER]\n[COURSE DATA]\n0 50\n10 50\n[END COURSE DATA]\n"
        : "<workout_file><workout><SteadyState Duration=\"600\" Power=\"0.6\"/></workout></workout_file>")
    }
    add("bom erg", "bom.erg", data: Data([0xEF, 0xBB, 0xBF]) + Data("[COURSE HEADER]\nFTP = 200\nMINUTES WATTS\n[END COURSE HEADER]\n[COURSE DATA]\n0 100\n10 100\n[END COURSE DATA]\n".utf8))
    add("latin1 mrc", "latin.mrc", data: Data("[COURSE HEADER]\nDESCRIPTION = Caf\u{e9}\nMINUTES PERCENT\n[END COURSE HEADER]\n[COURSE DATA]\n0 50\n10 50\n[END COURSE DATA]\n".utf8).replacingUTF8WithLatin1())
    let broken = ["<a>\n<b>\n</a>\n</c>\n", "<a>\n<b>\n</a>\n</c>", "<a>\n<b>\n</a>\n\n\n</c>\n", "<a>\n<b>\n</a>\n",
                  "<a>\n\n<b x=\"1\" x=\"2\"/>\n</a>\n\n", "<a>&foo;\n</a>\n", "<a></a>\n<b/>\n", "x<a/>", "", "  \n", "<a>\n<b>\n",
                  "<a b=1/>", "<a>\n</A>\n", "<?xml version=\"1.0\"?>\n<!DOCTYPE a>\n<a>&nbsp;</a>", "<a>\n<b><c>\n</b>\n</a>\n",
                  "<a x=\"<\"/>", "<a>\n</a>\njunk\n", "<a>\n<b>\n\n", "<a>\n<b>\nx\ny", "<a>\n<b>\nx\ny\n", "<a>\n<b", "<a>\n<b>\n<c",
                  "<a>\n<b x=\"1\n\n", "<a>\n</b>\n\n</a>", "<a>\n</b>\n\n</a>\n\n\nx", "<a>\n<!-- unterminated\n\n", "<a>\n&amp\n\n</a>",
                  "<a>\n&#0;\n</a>\n", "\n\n<a/>", "<a>\n</a>\n\n<a/>\n", "<a>\n<b>\n</a>\n\n", "<a>\n<b>\n</a>\n</a>\n",
                  "<a>\n\n\n</b>\n</a>\n</a>\n",
                  "<workout_file>\n<name>A &amp; B &#65;&#x42; <![CDATA[<raw>]]></name>\n<workout><SteadyState Duration='300' Power='0.8'>"
                    + "<textevent timeoffset=\"0\" message=\"two\n\tlines\"/></SteadyState></workout>\n</workout_file>",
                  "<workout_file>\n<workout>\n<SteadyState Duration=\"300\" Power=\"0.8\"/>\n</workout>\n</workout_file>\n<extra/>",
                  "<workout_file><workout><SteadyState Duration=\"300\" Power=\"0.8\"/></workout></Workout_File>",
                  "<other/>", "<workout_file><name>x</name></workout_file>", "<workout_file><SPORTTYPE> Run </SPORTTYPE><workout/></workout_file>"]
    for (k, text) in broken.enumerated() { add("xml \(k)", "xml-\(k).zwo", text: text) }
    var rng = Golden.Seeded(state: 0x1A5_0F11E5)
    for k in 0..<150 { add("seeded zwo \(k)", "seeded-\(k).zwo", text: WorkoutFileGenerators.zwo(&rng), context: contexts[k % 3]) }
    for k in 0..<60 { add("seeded erg \(k)", "seeded-\(k).erg", text: WorkoutFileGenerators.course(&rng, mrc: false), context: contexts[k % 3]) }
    for k in 0..<60 { add("seeded mrc \(k)", "seeded-\(k).mrc", text: WorkoutFileGenerators.course(&rng, mrc: true), context: contexts[k % 3]) }
    for k in 0..<150 { add("seeded fit \(k)", "seeded-\(k).fit", data: WorkoutFileGenerators.fit(&rng), context: contexts[k % 3]) }
    try Golden.check("workouts/import", cases)
  }

  /// Every catalog workout and seeded custom ones written as .zwo, read back, and sent as a planned workout.
  @Test func exports() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0xE8_9087)
    let day = Calendar.golden.date(from: DateComponents(year: 2026, month: 3, day: 23, hour: 18))!
    let templates = WorkoutLibrary.families + [
      "wu10@45-70 10@~60r85{Ride as you like} 3x(4@110{Go}, 3@50) cd8@65-40", "wu10@45-70 ramp10@80-110 5@50 cd8@65-40",
      "5@~60{Spin easy} 5@90{Settle in}{60s:Halfway}", "10@60{A \"quoted\" <tag> & more}", "wu10 8x(10s@!200, 5@55) cd8",
    ].enumerated().map { CustomWorkout(id: "custom-export-\($0.offset)", name: "Export & \($0.offset)", notation: $0.element).template! }
    for template in templates {
      let ftp = Double(rng.int(150...350))
      let variant: RideVariant = rng.chance(0.5) ? .indoor : .outdoor
      let date = Calendar.golden.date(byAdding: .day, value: rng.int(0...20), to: day)!
      let session = PlannedSession(id: "s-\(template.id)", date: date, kind: .ride(templateID: template.id, variant: variant),
                                   plannedTSS: 50, durationMinutes: 60, isKey: false)
      let xml = ZwoWriter.xml(for: template, ftp: ftp, variant: variant)
      let back = try? WorkoutImporter.read(Data(xml.utf8), fileName: "x.zwo", context: WorkoutImportContext(ftp: ftp))
      cases.append(Golden.Case(template.id, input: goldenObject(["template": template, "ftp": ftp, "variant": variant,
                                                                 "session": session]),
                               output: goldenObject(["xml": xml, "fileName": ZwoWriter.fileName(for: session, template: template),
                                                     "readBack": back?.notation, "readBackNotes": back?.notes,
                                                     "planned": PlannedWorkout(session: session, template: template, ftp: ftp),
                                                     "plannedDefault": PlannedWorkout(session: session, template: template, ftp: ftp,
                                                                                      variant: nil)])))
    }
    try Golden.check("workouts/export", cases)
  }

  /// Drafts from the builder, seeded, previewed as the builder shows them.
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

private extension Data {
  /// The same text with "é" (UTF-8 C3 A9) as its Latin-1 byte, so the file isn't valid UTF-8.
  func replacingUTF8WithLatin1() -> Data {
    var out = Data()
    var i = startIndex
    while i < endIndex {
      if self[i] == 0xC3, i + 1 < endIndex, self[i + 1] == 0xA9 {
        out.append(0xE9)
        i += 2
      } else {
        out.append(self[i])
        i += 1
      }
    }
    return out
  }
}
