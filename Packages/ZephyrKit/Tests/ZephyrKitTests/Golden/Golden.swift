import Foundation
import Testing
@testable import ZephyrKit

/// The Swift engine's answers written as JSON for the TypeScript engine's parity tests (spec/composites/backend.md).
/// Rewrite them with `scripts/write-goldens.sh`; otherwise, run in the goldens' time zone, each test checks the
/// committed file still matches what Swift computes, so a ZephyrKit change can't silently leave the goldens behind.
enum Golden {
  /// Plans lay out days in the device's time zone; goldens pin one with DST, so day arithmetic across it is covered.
  static let timeZone = "Europe/Amsterdam"
  static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../../../../engine/test/golden").standardizedFileURL
  static var writing: Bool { ProcessInfo.processInfo.environment["ZEPHYR_WRITE_GOLDENS"] == "1" }
  static var inZone: Bool { TimeZone.current.identifier == timeZone }
  /// What `.now` and fresh UUIDs become in the file, so a rewrite only changes what the engine changed.
  static let nowSentinel = "2001-01-01T00:00:00Z"

  struct Case {
    let name: String
    let input: AnyEncodable
    let output: AnyEncodable

    init(_ name: String, input: some Encodable, output: some Encodable) {
      self.name = name
      self.input = AnyEncodable(input)
      self.output = AnyEncodable(output)
    }
  }

  private struct Document: Encodable {
    let timeZone: String
    let catalog: String
    let cases: [Entry]
  }

  private struct Entry: Encodable {
    let name: String
    let input: AnyEncodable
    let output: AnyEncodable
  }

  /// Writes `engine/test/golden/<file>.json` when rewriting, else checks it; outside the goldens' time zone it only
  /// checks that every case encodes.
  static func check(_ file: String, _ cases: [Case], sourceLocation: SourceLocation = #_sourceLocation) throws {
    let names = cases.map(\.name)
    #expect(Set(names).count == names.count, "case names repeat in \(file)", sourceLocation: sourceLocation)
    let document = Document(timeZone: timeZone, catalog: WorkoutLibrary.version,
                            cases: cases.map { Entry(name: $0.name, input: $0.input, output: $0.output) })
    let encoder = JSONEncoder.zephyr
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let text = normalized(String(decoding: try encoder.encode(document), as: UTF8.self)) + "\n"
    let url = root.appendingPathComponent("\(file).json")
    guard inZone else { return }
    if writing {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try text.write(to: url, atomically: true, encoding: .utf8)
      return
    }
    let committed = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    #expect(committed == text, "engine/test/golden/\(file).json is stale: run scripts/write-goldens.sh",
            sourceLocation: sourceLocation)
  }

  /// Fresh UUIDs become `id-N` in order of appearance and `.now` stamps the sentinel; the TypeScript side relabels its
  /// own fresh ids the same way.
  static func normalized(_ text: String) -> String {
    var labels: [String: String] = [:]
    let uuid = #/[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}/#
    var out = text.replacing(uuid) { match in
      let key = String(match.output).uppercased()
      if let label = labels[key] { return label }
      let label = "id-\(labels.count + 1)"
      labels[key] = label
      return label
    }
    out = out.replacing(#/"(at|updatedAt)":"[^"]*"/#) { match in "\"\(match.output.1)\":\"\(nowSentinel)\"" }
    return out
  }

  /// A deterministic generator for seeded random inputs (SplitMix64), the same sequence on every machine.
  struct Seeded {
    var state: UInt64

    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var z = state
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return z ^ (z >> 31)
    }

    /// A whole number in `range`.
    mutating func int(_ range: ClosedRange<Int>) -> Int {
      range.lowerBound + Int(next() % UInt64(range.upperBound - range.lowerBound + 1))
    }

    /// A fraction in [0, 1) on a 1/1024 grid, so inputs print exactly.
    mutating func unit() -> Double { Double(next() % 1024) / 1024 }

    mutating func pick<T>(_ items: [T]) -> T { items[int(0...items.count - 1)] }

    mutating func chance(_ p: Double) -> Bool { unit() < p }
  }
}

/// Any `Encodable`, so one golden file can hold cases of different shapes.
struct AnyEncodable: Encodable {
  private let encodeValue: (Encoder) throws -> Void

  init(_ value: any Encodable) {
    // Through a container, so the encoder's date strategy applies to a bare Date too.
    encodeValue = { encoder in
      var container = encoder.singleValueContainer()
      try container.encode(value)
    }
  }

  func encode(to encoder: Encoder) throws { try encodeValue(encoder) }
}

/// A JSON object of mixed values, for a case's input or output.
func goldenObject(_ fields: KeyValuePairs<String, any Encodable>) -> [String: AnyEncodable] {
  Dictionary(fields.map { ($0.key, AnyEncodable($0.value)) }, uniquingKeysWith: { first, _ in first })
}

extension Calendar {
  /// The training calendar in the goldens' time zone, for building inputs.
  static var golden: Calendar {
    var calendar = Calendar.training
    calendar.timeZone = TimeZone(identifier: Golden.timeZone)!
    return calendar
  }
}
