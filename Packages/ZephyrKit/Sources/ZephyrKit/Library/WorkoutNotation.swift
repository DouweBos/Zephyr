import Foundation

/// The compact text the library is written in, so workouts are data rather than code.
///
///     wu10 3x(12@88-93, 5@55) e20@65 cd8
///
/// - `wuN` / `cdN`: N-minute warm-up (45→70%) or cool-down (65→40%).
/// - `D@P` or `D@L-H`: D minutes (or `30s` seconds) at P% of FTP, or a range; `rNN` adds a cadence.
/// - `D@!P`: ridden all out with the trainer released; P is the expected effort, for load and the profile.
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
  private static func tokenize(_ text: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    var depth = 0
    for char in text {
      if char == "(" { depth += 1 }
      if char == ")" { depth -= 1 }
      if char == " " && depth == 0 {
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
    if let open = token.firstIndex(of: "("), token.hasSuffix(")") {
      let head = token[..<open]
      guard head.hasSuffix("x"), let count = Int(head.dropLast()), count > 0 else {
        throw ParseError.badToken(token)
      }
      let inner = token[token.index(after: open)..<token.index(before: token.endIndex)]
      let parts = splitTopLevel(String(inner)).map { $0.trimmingCharacters(in: .whitespaces) }
      let block = try parts.flatMap { try parseToken($0) }
      return Array(repeating: block, count: count).flatMap { $0 }
    }
    if token.contains("(") || token.contains(")") { throw ParseError.unbalanced }
    if token.hasPrefix("wu"), let minutes = Int(token.dropFirst(2)) {
      return [WorkoutStep(kind: .warmup, durationSec: minutes * 60, powerLow: 0.45, powerHigh: 0.70)]
    }
    if token.hasPrefix("cd"), let minutes = Int(token.dropFirst(2)) {
      return [WorkoutStep(kind: .cooldown, durationSec: minutes * 60, powerLow: 0.65, powerHigh: 0.40)]
    }
    return [try parseSteady(token)]
  }

  /// Splits on commas outside parentheses, so `2x(3x(…), 5@55)` keeps its inner group.
  private static func splitTopLevel(_ text: String) -> [String] {
    var parts: [String] = []
    var current = ""
    var depth = 0
    for char in text {
      if char == "(" { depth += 1 }
      if char == ")" { depth -= 1 }
      if char == "," && depth == 0 {
        parts.append(current)
        current = ""
      } else {
        current.append(char)
      }
    }
    parts.append(current)
    return parts
  }

  private static func parseSteady(_ token: String) throws -> WorkoutStep {
    let halves = token.split(separator: "@", maxSplits: 1).map(String.init)
    guard halves.count == 2 else { throw ParseError.badToken(token) }
    let duration = try parseDuration(halves[0], token: token)
    var target = halves[1]
    let allOut = target.hasPrefix("!")
    if allOut { target.removeFirst() }
    var cadence: Int?
    if let r = target.firstIndex(of: "r") {
      cadence = Int(target[target.index(after: r)...])
      target = String(target[..<r])
    }
    let bounds = target.split(separator: "-").compactMap { Double($0) }
    guard bounds.count == 1 || bounds.count == 2 else { throw ParseError.badToken(token) }
    return WorkoutStep(kind: .steady, durationSec: duration, powerLow: bounds[0] / 100, powerHigh: bounds.last! / 100, cadence: cadence,
                        allOut: allOut)
  }

  private static func parseDuration(_ text: String, token: String) throws -> Int {
    if text.hasSuffix("s"), let seconds = Int(text.dropLast()) { return seconds }
    if let minutes = Double(text) { return Int(minutes * 60) }
    throw ParseError.badToken(token)
  }

  /// Hard blocks become intervals and the easy blocks between them recoveries, which is how players and devices show them.
  private static func classify(_ steps: [WorkoutStep]) -> [WorkoutStep] {
    let hasHard = steps.contains { $0.target >= 0.80 && $0.kind == .steady }
    return steps.map { step in
      guard step.kind == .steady else { return step }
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
