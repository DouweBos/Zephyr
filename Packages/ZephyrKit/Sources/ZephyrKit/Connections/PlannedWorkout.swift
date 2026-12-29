import Foundation

/// A planned ride in absolute watts, the shape the Worker sends to Garmin and Zwift.
public struct PlannedWorkout: Codable, Hashable, Sendable, Identifiable {
  public struct Step: Codable, Hashable, Sendable {
    public var kind: String
    public var durationSec: Int
    public var targetWattsLow: Int
    public var targetWattsHigh: Int
    public var cadence: Int?
  }

  public var id: String
  /// `YYYY-MM-DD`.
  public var date: String
  public var name: String
  public var description: String
  public var ftp: Int
  public var steps: [Step]

  public init(session: PlannedSession, template: WorkoutTemplate, ftp: Double, variant: RideVariant? = nil) {
    let variant = variant ?? session.kind.variant ?? .indoor
    id = session.id
    date = ISO8601.day(session.date)
    name = template.name
    description = template.summary
    self.ftp = Int(ftp.rounded())
    steps = template.steps(for: variant).map { step in
      // 0 W is the Worker's open target: Garmin shows no power target and Zwift rides it free.
      guard !step.releasesTrainer else {
        return Step(kind: step.kind.deliveryKind, durationSec: step.durationSec, targetWattsLow: 0, targetWattsHigh: 0,
                    cadence: step.cadence)
      }
      return Step(kind: step.kind.deliveryKind, durationSec: step.durationSec,
           targetWattsLow: Int((min(step.powerLow, step.powerHigh) * ftp).rounded()),
           targetWattsHigh: Int((max(step.powerLow, step.powerHigh) * ftp).rounded()), cadence: step.cadence)
    }
  }

  public var durationSec: Int { steps.reduce(0) { $0 + $1.durationSec } }
}

/// Zwift workout files (.zwo). Power is a fraction of FTP with `ftpOverride` set, so Zwift rides Zephyr's watts.
public enum ZwoWriter {
  public static func xml(for template: WorkoutTemplate, ftp: Double, variant: RideVariant = .indoor) -> String {
    var lines = [
      "<workout_file>",
      "  <author>Zephyr</author>",
      "  <name>\(escape(template.name))</name>",
      "  <description>\(escape(template.summary))</description>",
      "  <sportType>bike</sportType>",
      "  <ftpOverride>\(Int(ftp.rounded()))</ftpOverride>",
      "  <tags><tag name=\"\(escape(template.category.title))\"/></tags>",
      "  <workout>",
    ]
    for step in template.steps(for: variant) {
      let cadence = step.cadence.map { " Cadence=\"\($0)\"" } ?? ""
      let ramp = "Duration=\"\(step.durationSec)\" PowerLow=\"\(f(step.powerLow))\" PowerHigh=\"\(f(step.powerHigh))\"\(cadence)"
      let element: String = switch step.kind {
      case .warmup: "Warmup \(ramp)"
      case .cooldown: "Cooldown \(ramp)"
      case .ramp: "Ramp \(ramp)"
      case _ where step.releasesTrainer: "FreeRide Duration=\"\(step.durationSec)\"\(cadence)"
      default: "SteadyState Duration=\"\(step.durationSec)\" Power=\"\(f(step.target))\"\(cadence)"
      }
      guard !step.cues.isEmpty else {
        lines.append("    <\(element)/>")
        continue
      }
      // Cues become Zwift's text events, timed from the start of their step.
      lines.append("    <\(element)>")
      for cue in step.cues {
        lines.append("      <textevent timeoffset=\"\(cue.offsetSec)\" message=\"\(escape(cue.text))\"/>")
      }
      lines.append("    </\(element.prefix { $0 != " " })>")
    }
    lines += ["  </workout>", "</workout_file>"]
    return lines.joined(separator: "\n") + "\n"
  }

  public static func fileName(for session: PlannedSession, template: WorkoutTemplate) -> String {
    let safe = template.name.replacingOccurrences(of: "[^A-Za-z0-9]+", with: "-", options: .regularExpression)
    return "Zephyr-\(ISO8601.day(session.date))-\(safe).zwo"
  }

  private static func f(_ value: Double) -> String { String(format: "%.3f", value) }

  private static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
  }
}

/// Keeps a folder of .zwo files in step with the next week's indoor sessions: writes new ones, rewrites changed ones,
/// deletes ones no longer planned. Zwift picks up `~/Documents/Zwift/Workouts/<zwift id>/` on the Mac.
public struct ZwoFolderSync {
  public let directory: URL
  private let fileManager: FileManager

  public init(directory: URL, fileManager: FileManager = .default) {
    self.directory = directory
    self.fileManager = fileManager
  }

  public struct Result: Equatable, Sendable {
    public var written: [String] = []
    public var removed: [String] = []
  }

  @discardableResult
  public func sync(sessions: [(PlannedSession, WorkoutTemplate)], ftp: Double) throws -> Result {
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    var result = Result()
    var wanted = Set<String>()
    for (session, template) in sessions {
      let name = ZwoWriter.fileName(for: session, template: template)
      wanted.insert(name)
      let url = directory.appendingPathComponent(name)
      let xml = ZwoWriter.xml(for: template, ftp: ftp)
      if (try? String(contentsOf: url, encoding: .utf8)) != xml {
        try xml.write(to: url, atomically: true, encoding: .utf8)
        result.written.append(name)
      }
    }
    // Only files Zephyr wrote are ever removed.
    for name in (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
    where name.hasPrefix("Zephyr-") && name.hasSuffix(".zwo") && !wanted.contains(name) {
      try fileManager.removeItem(at: directory.appendingPathComponent(name))
      result.removed.append(name)
    }
    return result
  }
}
