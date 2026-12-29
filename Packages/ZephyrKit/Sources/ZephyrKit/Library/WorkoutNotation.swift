import Foundation

/// The compact text the library is written in, so workouts are data rather than code.
///
///     wu10 3x(12@88-93, 5@55) e20@65 cd8
///
/// - `wuN` / `cdN`: N-minute warm-up (45→70%) or cool-down (65→40%); `wuN@40-75` ramps between the given percentages.
/// - `rampN@L-H`: a ramp from L% to H% in the body of the workout, counted as work.
/// - `D@P` or `D@L-H`: D minutes (or `30s` seconds) at P% of FTP, or a range; `rNN` adds a cadence.
/// - `D@!P`: ridden all out with the trainer released; P is the expected effort, for load and the profile.
/// - `D@~P`: a free ride with the trainer released; P is the expected effort, for load and the profile.
/// - `{text}` or `{30s:text}` after a step: a cue shown at its start, or that far into it.
/// - `Nx(…)`: repeat the comma-separated steps N times.
public enum WorkoutNotation {
  public enum ParseError: Error, Equatable {
    case badToken(String)
    case unbalanced
  }

  public static func parse(_ text: String) throws -> [WorkoutStep] {
    var tokens = tokenize(text)
    tokens.reverse()
    var steps: [WorkoutStep] = []
    while let token = tokens.popLast() {
      steps += try parseToken(token)
    }
    return classify(steps)
  }

  /// Splits on spaces, keeping `Nx(…)` groups (which contain spaces and commas) whole.
  static func tokenize(_ text: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    var depth = 0
    var inCue = false
    for char in text {
      if char == "{" { inCue = true }
      if char == "}" { inCue = false }
      if !inCue && char == "(" { depth += 1 }
      if !inCue && char == ")" { depth -= 1 }
      if char == " " && depth == 0 && !inCue {
        if !current.isEmpty { tokens.append(current) }
        current = ""
      } else {
        current.append(char)
      }
    }
    if !current.isEmpty { tokens.append(current) }
    return tokens
  }

  private static func parseToken(_ token: String) throws -> [WorkoutStep] {
    if !token.hasSuffix("}"), let open = token.firstIndex(of: "("), token.hasSuffix(")") {
      let head = token[..<open]
      guard head.hasSuffix("x"), let count = Int(head.dropLast()), count > 0 else {
        throw ParseError.badToken(token)
      }
      let inner = token[token.index(after: open)..<token.index(before: token.endIndex)]
      let parts = splitTopLevel(String(inner)).map { $0.trimmingCharacters(in: .whitespaces) }
      let block = try parts.flatMap { try parseToken($0) }
      return Array(repeating: block, count: count).flatMap { $0 }
    }
    let (body, cues) = try splitCues(token)
    if body.contains("(") || body.contains(")") { throw ParseError.unbalanced }
    var step = try parseStep(body, token: token)
    step.cues = cues
    return [step]
  }

  private static func parseStep(_ body: String, token: String) throws -> WorkoutStep {
    if body.hasPrefix("ramp") {
      let parts = body.dropFirst(4).split(separator: "@", maxSplits: 1).map(String.init)
      let bounds = parts.count == 2 ? parts[1].split(separator: "-").compactMap { Double($0) } : []
      guard let first = parts.first, bounds.count == 2 else { throw ParseError.badToken(token) }
      let duration = try parseDuration(first, token: token)
      guard duration > 0 else { throw ParseError.badToken(token) }
      return WorkoutStep(kind: .ramp, durationSec: duration, powerLow: bounds[0] / 100, powerHigh: bounds[1] / 100)
    }
    for (prefix, kind, low, high) in [("wu", StepKind.warmup, 0.45, 0.70), ("cd", StepKind.cooldown, 0.65, 0.40)]
    where body.hasPrefix(prefix) {
      let parts = body.dropFirst(2).split(separator: "@", maxSplits: 1).map(String.init)
      guard let first = parts.first else { throw ParseError.badToken(token) }
      let duration = try parseDuration(first, token: token)
      guard parts.count == 2 else { return WorkoutStep(kind: kind, durationSec: duration, powerLow: low, powerHigh: high) }
      let bounds = parts[1].split(separator: "-").compactMap { Double($0) }
      guard bounds.count == 2 else { throw ParseError.badToken(token) }
      return WorkoutStep(kind: kind, durationSec: duration, powerLow: bounds[0] / 100, powerHigh: bounds[1] / 100)
    }
    return try parseSteady(body, token: token)
  }

  /// Peels trailing `{…}` cues off a step; `{30s:…}` places one 30 s into the step.
  private static func splitCues(_ token: String) throws -> (String, [WorkoutCue]) {
    var body = token
    var cues: [WorkoutCue] = []
    while body.hasSuffix("}") {
      guard let open = body.lastIndex(of: "{") else { throw ParseError.unbalanced }
      var text = String(body[body.index(after: open)..<body.index(before: body.endIndex)])
      body = String(body[..<open])
      var offset = 0
      if let colon = text.firstIndex(of: ":"), text[..<colon].hasSuffix("s"), let seconds = Int(text[..<colon].dropLast()) {
        offset = seconds
        text = String(text[text.index(after: colon)...])
      }
      cues.insert(WorkoutCue(offsetSec: offset, text: text), at: 0)
    }
    if body.contains("{") || body.contains("}") { throw ParseError.unbalanced }
    return (body, cues)
  }

  /// Splits on commas outside parentheses, so `2x(3x(…), 5@55)` keeps its inner group.
  static func splitTopLevel(_ text: String) -> [String] {
    var parts: [String] = []
    var current = ""
    var depth = 0
    var inCue = false
    for char in text {
      if char == "{" { inCue = true }
      if char == "}" { inCue = false }
      if !inCue && char == "(" { depth += 1 }
      if !inCue && char == ")" { depth -= 1 }
      if char == "," && depth == 0 && !inCue {
        parts.append(current)
        current = ""
      } else {
        current.append(char)
      }
    }
    parts.append(current)
    return parts
  }

  private static func parseSteady(_ body: String, token: String) throws -> WorkoutStep {
    let halves = body.split(separator: "@", maxSplits: 1).map(String.init)
    guard halves.count == 2 else { throw ParseError.badToken(token) }
    let duration = try parseDuration(halves[0], token: token)
    var target = halves[1]
    let allOut = target.hasPrefix("!")
    let freeRide = target.hasPrefix("~")
    if allOut || freeRide { target.removeFirst() }
    var cadence: Int?
    if let r = target.firstIndex(of: "r") {
      cadence = Int(target[target.index(after: r)...])
      target = String(target[..<r])
    }
    let bounds = target.split(separator: "-").compactMap { Double($0) }
    guard bounds.count == 1 || bounds.count == 2 else { throw ParseError.badToken(token) }
    guard duration > 0 else { throw ParseError.badToken(token) }
    return WorkoutStep(kind: .steady, durationSec: duration, powerLow: bounds[0] / 100, powerHigh: bounds.last! / 100, cadence: cadence,
                        allOut: allOut, freeRide: freeRide)
  }

  private static func parseDuration(_ text: String, token: String) throws -> Int {
    if text.hasSuffix("s"), let seconds = Int(text.dropLast()) { return seconds }
    if let minutes = Double(text) { return Int(minutes * 60) }
    throw ParseError.badToken(token)
  }

  /// Hard blocks become intervals and the easy blocks between them recoveries, which is how players and devices show them.
  private static func classify(_ steps: [WorkoutStep]) -> [WorkoutStep] {
    let hasHard = steps.contains { $0.target >= 0.80 && $0.kind == .steady && !$0.freeRide }
    return steps.map { step in
      guard step.kind == .steady, !step.freeRide else { return step }
      var step = step
      if step.allOut || step.target >= 1.0 || (step.target >= 0.80 && step.durationSec <= 30 * 60) {
        step.kind = .interval
      } else if hasHard && step.target <= 0.60 {
        step.kind = .recovery
      }
      return step
    }
  }
}
