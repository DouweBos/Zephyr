import Foundation

/// ERG and MRC course files: a `[COURSE HEADER]` of `KEY = value` lines and a units line (`MINUTES WATTS`,
/// `MINUTES PERCENT`, or seconds or milliseconds instead of minutes), then `[COURSE DATA]` as time–target points joined by
/// straight lines, and optional `[COURSE TEXT]` messages (seconds, text). ERG targets are watts, read against the header's
/// FTP or else the rider's; MRC targets are % of FTP.
enum CourseFileReader {
  private enum Section {
    case none, header, data, text

    init(heading: String) {
      self = switch heading.uppercased().filter({ !$0.isWhitespace }) {
      case "[COURSEHEADER]": .header
      case "[COURSEDATA]": .data
      case "[COURSETEXT]": .text
      default: .none
      }
    }
  }

  /// The file's sections as read, before the points become steps.
  private struct Course {
    var header: [String: String] = [:]
    var units = ""
    var points: [(time: Double, value: Double)] = []
    var messages: [(second: Int, text: String)] = []
    var hasData = false

    var secondsPerUnit: Double {
      if units.contains("MILLISECOND") || units.split(separator: " ").contains("MS") { return 0.001 }
      return units.contains("SECOND") ? 1 : 60
    }
  }

  static func read(_ data: Data, fileName: String, format: WorkoutImport.Format,
                   context: WorkoutImportContext) throws -> WorkoutImporter.Parsed {
    let fail = { (reason: String) in WorkoutImportError.unreadable(fileName: fileName, format: format, reason: reason) }
    let course = try parse(String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? "", fail: fail)
    guard course.hasData else { throw fail("it has no [COURSE DATA] section") }
    guard course.points.count >= 2 else { throw WorkoutImportError.noSteps(fileName: fileName) }

    var parsed = WorkoutImporter.Parsed()
    let percent = course.units.contains("PERCENT") || (!course.units.contains("WATT") && format == .mrc)
    var ftp = 1.0
    if !percent {
      if let value = course.header["FTP"].flatMap(Double.init), value > 0 {
        ftp = value
      } else if context.ftp > 0 {
        ftp = context.ftp
        parsed.notes.append("The file gives no FTP, so its watts were read against yours (\(Int(context.ftp.rounded())) W).")
      } else {
        throw fail("its targets are watts and it gives no FTP")
      }
    }
    var steps = self.steps(course, share: { ((percent ? $0 / 100 : $0 / ftp)).wholePercent })
    attach(course.messages, to: &steps, notes: &parsed.notes)
    parsed.pieces = Piece.foldRepeats(steps)
    parsed.name = course.header["FILE NAME"].map { ($0 as NSString).deletingPathExtension }
    parsed.description = course.header["DESCRIPTION"]
    return parsed
  }

  private static func parse(_ text: String, fail: (String) -> WorkoutImportError) throws -> Course {
    var course = Course()
    var section = Section.none
    for (index, raw) in text.components(separatedBy: .newlines).enumerated() {
      let line = raw.trimmingCharacters(in: .whitespaces)
      guard !line.isEmpty, !line.hasPrefix(";"), !line.hasPrefix("#") else { continue }
      if line.hasPrefix("[") {
        section = Section(heading: line)
        course.hasData = course.hasData || section == .data
        continue
      }
      switch section {
      case .header: readHeader(line, into: &course)
      case .data: try readPoint(line, number: index + 1, into: &course, fail: fail)
      case .text: readMessage(line, into: &course)
      case .none: continue
      }
    }
    return course
  }

  private static func readPoint(_ line: String, number: Int, into course: inout Course,
                                fail: (String) -> WorkoutImportError) throws {
    let numbers = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," }).prefix(2).compactMap { Double($0) }
    guard numbers.count == 2, numbers.allSatisfy(\.isFinite) else { throw fail("line \(number) isn't a time and a target") }
    if let last = course.points.last, numbers[0] < last.time { throw fail("its times go backwards at line \(number)") }
    course.points.append((numbers[0], numbers[1]))
  }

  private static func readMessage(_ line: String, into course: inout Course) {
    let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
    guard parts.count >= 2, let second = Double(parts[0].trimmingCharacters(in: .whitespaces)) else { return }
    course.messages.append((Int(second.rounded()), String(parts[1])))
  }

  private static func readHeader(_ line: String, into course: inout Course) {
    guard let equals = line.firstIndex(of: "=") else {
      course.units = line.uppercased()
      return
    }
    course.header[line[..<equals].trimmingCharacters(in: .whitespaces).uppercased()] =
      line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
  }

  /// A level segment is a steady step (merged with the one before at the same target), a sloped one a ramp.
  private static func steps(_ course: Course, share: (Double) -> Double) -> [WorkoutStep] {
    var steps: [WorkoutStep] = []
    let scale = course.secondsPerUnit
    for (start, end) in zip(course.points, course.points.dropFirst()) where end.time > start.time {
      let duration = Int((end.time * scale).rounded()) - Int((start.time * scale).rounded())
      guard duration > 0 else { continue }
      let low = share(start.value), high = share(end.value)
      if low != high {
        steps.append(WorkoutStep(kind: high > low ? .warmup : .cooldown, durationSec: duration, powerLow: low, powerHigh: high))
      } else if let last = steps.last, !last.isRamp, last.powerLow == low {
        steps[steps.count - 1].durationSec += duration
      } else {
        steps.append(WorkoutStep(kind: .steady, durationSec: duration, powerLow: low))
      }
    }
    return steps
  }

  /// Course text is timed from the start of the ride; each message becomes a cue on the step it falls in.
  private static func attach(_ messages: [(second: Int, text: String)], to steps: inout [WorkoutStep], notes: inout [String]) {
    var dropped = 0
    for message in messages {
      var start = 0
      guard let index = steps.firstIndex(where: { step in
        defer { start += step.durationSec }
        return message.second < start + step.durationSec
      }) else {
        dropped += 1
        continue
      }
      let stepStart = steps[..<index].reduce(0) { $0 + $1.durationSec }
      steps[index].cues.append(WorkoutCue(offsetSec: message.second - stepStart, text: message.text))
    }
    if dropped > 0 { notes.append("\(dropped) message\(dropped == 1 ? " was" : "s were") timed after the workout ends, not kept.") }
  }
}
