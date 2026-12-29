import Foundation

/// A workout file read into the rider's own workouts: Zwift (.zwo), ERG and MRC course files, and FIT workouts. The
/// result is written in the catalog's notation, like the builder's, with a line for anything it couldn't keep as written.
public struct WorkoutImport: Hashable, Sendable {
  public enum Format: String, CaseIterable, Sendable {
    case zwo, erg, mrc, fit

    public var title: String {
      switch self {
      case .zwo: "Zwift workout"
      case .erg: "ERG file"
      case .mrc: "MRC file"
      case .fit: "FIT workout"
      }
    }

    public init?(fileName: String) {
      switch (fileName as NSString).pathExtension.lowercased() {
      case "zwo": self = .zwo
      case "erg": self = .erg
      case "mrc": self = .mrc
      case "fit": self = .fit
      default: return nil
      }
    }

    /// Recognises a file by its first bytes when its extension says nothing.
    init?(sniffing data: Data) {
      let head = data.prefix(512)
      if head.count >= 12, head.dropFirst(8).prefix(4).elementsEqual(".FIT".utf8) {
        self = .fit
        return
      }
      let text = (String(bytes: head, encoding: .utf8) ?? String(bytes: head, encoding: .isoLatin1) ?? "").lowercased()
      if text.contains("<workout_file") {
        self = .zwo
      } else if text.contains("[course header]") {
        self = text.contains("percent") ? .mrc : .erg
      } else {
        return nil
      }
    }
  }

  public var format: Format
  public var fileName: String
  public var name: String
  public var description: String
  public var notation: String
  /// What wasn't kept as written, in riding order: one sentence each.
  public var notes: [String]
  /// Some steps ran until lap or a condition and were given a length, worth a look in the builder after saving.
  public var adjustedOpenSteps: Bool

  public init(format: Format, fileName: String, name: String, description: String, notation: String, notes: [String],
              adjustedOpenSteps: Bool = false) {
    self.format = format
    self.fileName = fileName
    self.name = name
    self.description = description
    self.notation = notation
    self.notes = notes
    self.adjustedOpenSteps = adjustedOpenSteps
  }

  public var steps: [WorkoutStep] { (try? WorkoutNotation.parse(notation)) ?? [] }

  /// The workout as it will be saved, under the given name and description.
  public func customWorkout(id: String = CustomWorkout.idPrefix + UUID().uuidString.lowercased(), name: String? = nil,
                            notes: String? = nil) -> CustomWorkout {
    CustomWorkout(id: id, name: (name ?? self.name).trimmingCharacters(in: .whitespacesAndNewlines), notation: notation,
                  notes: (notes ?? description).trimmingCharacters(in: .whitespacesAndNewlines))
  }
}

/// What turns absolute numbers in a file into shares of FTP: the rider's FTP and heart rates.
public struct WorkoutImportContext: Hashable, Sendable {
  public var ftp: Double
  public var maxHeartRate: Int
  public var thresholdHeartRate: Double

  public init(ftp: Double, maxHeartRate: Int = 190, thresholdHeartRate: Double? = nil) {
    self.ftp = ftp
    self.maxHeartRate = maxHeartRate
    self.thresholdHeartRate = thresholdHeartRate ?? Double(maxHeartRate) * 0.9
  }

  public init(profile: AthleteProfile, ftp: Double) {
    self.init(ftp: ftp, maxHeartRate: profile.maxHeartRate, thresholdHeartRate: profile.thresholdHeartRate)
  }
}

public enum WorkoutImportError: LocalizedError, Equatable {
  case unsupported(fileName: String)
  case unreadable(fileName: String, format: WorkoutImport.Format, reason: String)
  case notCycling(fileName: String, sport: String)
  case notAWorkout(fileName: String)
  case noSteps(fileName: String)

  public var errorDescription: String? {
    switch self {
    case .unsupported(let file):
      "“\(file)” isn't a workout file Zephyr reads. Import a Zwift workout (.zwo), an ERG or MRC file, or a FIT workout."
    case .unreadable(let file, let format, let reason): "“\(file)” isn't a readable \(format.title): \(reason)."
    case .notCycling(let file, let sport): "“\(file)” is a \(sport) workout; Zephyr imports cycling workouts."
    case .notAWorkout(let file): "“\(file)” is a FIT file but not a workout, such as a recorded ride. Import a FIT workout file."
    case .noSteps(let file): "“\(file)” has no steps to ride."
    }
  }
}

public enum WorkoutImporter {
  public static func read(_ data: Data, fileName: String, context: WorkoutImportContext) throws -> WorkoutImport {
    guard let format = WorkoutImport.Format(fileName: fileName) ?? WorkoutImport.Format(sniffing: data) else {
      throw WorkoutImportError.unsupported(fileName: fileName)
    }
    var parsed: Parsed
    switch format {
    case .zwo: parsed = try ZwoReader.read(data, fileName: fileName)
    case .erg, .mrc: parsed = try CourseFileReader.read(data, fileName: fileName, format: format, context: context)
    case .fit: parsed = try FITWorkoutReader.read(data, fileName: fileName, context: context)
    }
    parsed.pieces = Piece.placeRamps(Piece.prune(parsed.pieces))
    guard !parsed.pieces.isEmpty else { throw WorkoutImportError.noSteps(fileName: fileName) }
    let fallback = ((fileName as NSString).deletingPathExtension as String).trimmingCharacters(in: .whitespaces)
    var seen = Set<String>()
    return WorkoutImport(format: format, fileName: fileName,
                         name: parsed.name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? fallback,
                         description: parsed.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                         notation: Piece.notation(parsed.pieces), notes: parsed.notes.filter { seen.insert($0).inserted },
                         adjustedOpenSteps: parsed.adjustedOpenSteps)
  }

  /// What a reader hands back before it's written as notation.
  struct Parsed {
    var name: String?
    var description: String?
    var pieces: [Piece] = []
    var notes: [String] = []
    var adjustedOpenSteps = false
  }

  /// Expected effort of an all-out step by its length, as the catalog writes them: 200% for a sprint down to 110%
  /// beyond five minutes.
  static func allOutEffort(seconds: Int) -> Double {
    switch seconds {
    case ...15: 2.0
    case ...30: 1.7
    case ...60: 1.5
    case ...180: 1.3
    case ...300: 1.2
    default: 1.1
    }
  }

  /// Expected effort of a free ride where the file gives none (the builder's default).
  static let freeRideEffort = 0.60
}

/// A step, or steps repeated, as files nest them.
indirect enum Piece: Hashable, Sendable {
  case step(WorkoutStep)
  case repeated(Int, [Piece])

  var durationSec: Int {
    switch self {
    case .step(let step): step.durationSec
    case .repeated(let count, let pieces): count * pieces.reduce(0) { $0 + $1.durationSec }
    }
  }

  /// Drops empty steps and repeats, and unwraps a repeat done once.
  static func prune(_ pieces: [Piece]) -> [Piece] {
    pieces.flatMap { piece -> [Piece] in
      switch piece {
      case .step(let step): return step.durationSec > 0 ? [piece] : []
      case .repeated(let count, let inner):
        let kept = prune(inner)
        guard count > 0, !kept.isEmpty else { return [] }
        return count == 1 ? kept : [.repeated(count, kept)]
      }
    }
  }

  /// A ramp that opens the workout climbing to an easy target is its warm-up, one that closes it falling from an easy
  /// target its cool-down; every other ramp stays a general ramp, counted as work.
  static func placeRamps(_ pieces: [Piece]) -> [Piece] {
    var pieces = pieces
    if case .step(var first) = pieces.first, first.kind == .ramp, first.powerHigh >= first.powerLow, first.powerHigh <= easyRampTop {
      first.kind = .warmup
      pieces[0] = .step(first)
    }
    if case .step(var last) = pieces.last, last.kind == .ramp, last.powerLow > last.powerHigh, last.powerLow <= easyRampTop {
      last.kind = .cooldown
      pieces[pieces.count - 1] = .step(last)
    }
    return pieces
  }

  /// The highest target a warm-up or cool-down ramp reaches; the catalog's stop at 75%.
  static let easyRampTop = 0.80

  /// Folds runs of two to four steps that repeat back to back into `Nx(…)`, as Zwift and ERG files often spell sets out.
  static func foldRepeats(_ steps: [WorkoutStep]) -> [Piece] {
    var pieces: [Piece] = []
    var index = 0
    while index < steps.count {
      var best = (length: 0, count: 1)
      for length in 2...4 where index + 2 * length <= steps.count {
        let pattern = steps[index..<index + length]
        // Sets are written work first, so a run that starts easier than it ends is the tail of one rep and the next.
        guard pattern.first!.target >= pattern.last!.target else { continue }
        var count = 1
        while index + (count + 1) * length <= steps.count,
              steps[index + count * length..<index + (count + 1) * length].elementsEqual(pattern) {
          count += 1
        }
        if count >= 2, count * length > best.length * best.count { best = (length, count) }
      }
      if best.count >= 2 {
        pieces.append(.repeated(best.count, steps[index..<index + best.length].map(Piece.step)))
        index += best.length * best.count
      } else {
        pieces.append(.step(steps[index]))
        index += 1
      }
    }
    return pieces
  }

  // MARK: - Notation

  static func notation(_ pieces: [Piece]) -> String {
    pieces.map(\.token).joined(separator: " ")
  }

  private var token: String {
    switch self {
    case .repeated(let count, let pieces): return "\(count)x(\(pieces.map(\.token).joined(separator: ", ")))"
    case .step(let step):
      let duration = step.durationSec % 60 == 0 ? "\(step.durationSec / 60)" : "\(step.durationSec)s"
      let cadence = step.cadence.map { "r\($0)" } ?? ""
      let body: String
      if step.isRamp {
        let prefix = switch step.kind {
        case .cooldown: "cd"
        case .ramp: "ramp"
        default: "wu"
        }
        body = "\(prefix)\(duration)@\(Self.percent(step.powerLow))-\(Self.percent(step.powerHigh))"
      } else if step.freeRide {
        body = "\(duration)@~\(Self.percent(step.target))\(cadence)"
      } else if step.allOut {
        body = "\(duration)@!\(Self.percent(step.target))\(cadence)"
      } else {
        let low = Self.percent(step.powerLow), high = Self.percent(step.powerHigh)
        body = "\(duration)@\(low == high ? low : "\(low)-\(high)")\(cadence)"
      }
      return body + step.cues.map { Self.cue($0) }.joined()
    }
  }

  private static func percent(_ fraction: Double) -> String { "\(max(0, Int((fraction * 100).rounded())))" }

  /// Braces end a cue in the notation, so they're dropped from the text; a leading `30s:` would read as an offset.
  private static func cue(_ cue: WorkoutCue) -> String {
    let text = cue.text.filter { $0 != "{" && $0 != "}" }.split(whereSeparator: \.isNewline).joined(separator: " ")
      .trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { return "" }
    let guarded = cue.offsetSec == 0 && text.range(of: #"^\d+s:"#, options: .regularExpression) != nil ? "0s:\(text)" : text
    return cue.offsetSec > 0 ? "{\(cue.offsetSec)s:\(text)}" : "{\(guarded)}"
  }
}

extension String {
  var nonEmpty: String? { isEmpty ? nil : self }
}

extension Double {
  /// Shares of FTP are kept to the whole percent the notation writes.
  var wholePercent: Double { (self * 100).rounded() / 100 }
}
