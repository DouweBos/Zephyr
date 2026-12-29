import Foundation

/// Zwift workout files: `<workout_file>` with a name, description and sport, and a `<workout>` of blocks whose powers
/// are shares of FTP and durations seconds. Element and attribute names are read case-blind, as Zwift does.
enum ZwoReader {
  static func read(_ data: Data, fileName: String) throws -> WorkoutImporter.Parsed {
    let root = try XMLTree.parse(data, fileName: fileName)
    guard root.name == "workout_file" else {
      throw WorkoutImportError.unreadable(fileName: fileName, format: .zwo, reason: "it has no <workout_file> at its root")
    }
    if let sport = root.child("sporttype")?.text.lowercased(), !sport.isEmpty, sport != "bike" {
      throw WorkoutImportError.notCycling(fileName: fileName, sport: sport == "run" ? "running" : sport)
    }
    guard let workout = root.child("workout") else {
      throw WorkoutImportError.unreadable(fileName: fileName, format: .zwo, reason: "it has no <workout> section")
    }
    var parsed = WorkoutImporter.Parsed(name: root.child("name")?.text, description: root.child("description")?.text)
    var run: [WorkoutStep] = []
    func flush() {
      parsed.pieces += Piece.foldRepeats(run)
      run = []
    }
    for (index, block) in workout.children.enumerated() {
      let position = "Block \(index + 1)"
      switch block.name {
      case "intervalst":
        flush()
        if let piece = intervals(block, position: position, notes: &parsed.notes) { parsed.pieces.append(piece) }
      case "warmup", "cooldown", "ramp", "steadystate", "solidstate", "freeride", "maxeffort":
        if let step = step(block, position: position, notes: &parsed.notes) { run.append(step) }
      case "textevent":
        parsed.notes.append("A message outside any block wasn't kept.")
      default:
        parsed.notes.append("\(position) (<\(block.original)>) isn't a block Zephyr knows, so it was skipped.")
      }
    }
    flush()
    return parsed
  }

  private static func step(_ block: XMLTree.Node, position: String, notes: inout [String]) -> WorkoutStep? {
    guard let duration = block.seconds("duration"), duration > 0 else {
      notes.append("\(position) (<\(block.original)>) has no duration, so it was skipped.")
      return nil
    }
    let cadence = block.cadence()
    var step: WorkoutStep
    switch block.name {
    case "warmup", "cooldown", "ramp":
      guard let low = block.number("powerlow"), let high = block.number("powerhigh") else {
        notes.append("\(position) (<\(block.original)>) has no powers, so it was skipped.")
        return nil
      }
      // Zwift ramps run from PowerLow to PowerHigh whatever the element; a ramp mid-workout rides as either.
      let kind: StepKind = block.name == "warmup" ? .warmup : block.name == "cooldown" ? .cooldown : high >= low ? .warmup : .cooldown
      step = WorkoutStep(kind: kind, durationSec: duration, powerLow: low.wholePercent, powerHigh: high.wholePercent)
      if cadence != nil { notes.append("\(position)'s cadence wasn't kept: ramps carry no cadence in Zephyr.") }
    case "freeride":
      step = WorkoutStep(kind: .steady, durationSec: duration, powerLow: WorkoutImporter.freeRideEffort, cadence: cadence,
                         freeRide: true)
    case "maxeffort":
      step = WorkoutStep(kind: .steady, durationSec: duration, powerLow: WorkoutImporter.allOutEffort(seconds: duration),
                         cadence: cadence, allOut: true)
    default:
      guard let (low, high) = block.power(single: "power", low: "powerlow", high: "powerhigh") else {
        notes.append("\(position) (<\(block.original)>) has no power, so it was skipped.")
        return nil
      }
      step = WorkoutStep(kind: .steady, durationSec: duration, powerLow: low.wholePercent, powerHigh: high.wholePercent,
                         cadence: cadence)
    }
    let (cues, dropped) = block.cues(within: 0..<duration)
    step.cues = cues
    if dropped > 0 { notes.append("\(position) had \(dropped) message\(dropped == 1 ? "" : "s") timed past its end, not kept.") }
    return step
  }

  private static func intervals(_ block: XMLTree.Node, position: String, notes: inout [String]) -> Piece? {
    guard let on = block.seconds("onduration"), on > 0,
          let onPower = block.power(single: "onpower", low: "poweronlow", high: "poweronhigh") else {
      notes.append("\(position) (<IntervalsT>) has no on duration or power, so it was skipped.")
      return nil
    }
    let off = block.seconds("offduration") ?? 0
    let offPower = block.power(single: "offpower", low: "powerofflow", high: "poweroffhigh") ?? (0.5, 0.5)
    let repeats = max(1, Int(block.number("repeat") ?? 1))
    var onStep = WorkoutStep(kind: .steady, durationSec: on, powerLow: onPower.0.wholePercent, powerHigh: onPower.1.wholePercent,
                             cadence: block.cadence())
    var offStep = WorkoutStep(kind: .steady, durationSec: off, powerLow: offPower.0.wholePercent,
                              powerHigh: offPower.1.wholePercent, cadence: block.number("cadenceresting").map { Int($0.rounded()) })
    // Messages are timed from the set's start: those in the first rep ride every rep, later ones can't be kept.
    let (onCues, _) = block.cues(within: 0..<on)
    let (offCues, _) = block.cues(within: on..<on + off, from: on)
    onStep.cues = onCues
    offStep.cues = offCues
    let later = block.children.filter { $0.name == "textevent" }.count - onCues.count - offCues.count
    if later > 0 {
      let verb = later == 1 ? "message after the first interval wasn't" : "messages after the first interval weren't"
      notes.append("\(position)'s \(later) \(verb) kept; the first interval's show every rep.")
    }
    return .repeated(repeats, [.step(onStep), .step(offStep)])
  }
}

/// Just enough of an XML document to read workout files: elements with lowercased names and attributes, and text.
enum XMLTree {
  final class Node {
    let name: String
    let original: String
    let attributes: [String: String]
    var children: [Node] = []
    var text = ""

    init(name: String, attributes: [String: String]) {
      original = name
      self.name = name.lowercased()
      self.attributes = Dictionary(attributes.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    func child(_ name: String) -> Node? { children.first { $0.name == name } }

    func number(_ attribute: String) -> Double? {
      attributes[attribute].flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }.flatMap { $0.isFinite ? $0 : nil }
    }

    func seconds(_ attribute: String) -> Int? { number(attribute).map { Int($0.rounded()) } }

    /// A single power, or the middle of a low–high range kept as the range.
    func power(single: String, low: String, high: String) -> (Double, Double)? {
      if let value = number(single) { return (value, value) }
      guard let lower = number(low), let upper = number(high) else { return nil }
      return (min(lower, upper), max(lower, upper))
    }

    func cadence() -> Int? {
      if let value = number("cadence") { return Int(value.rounded()) }
      guard let low = number("cadencelow"), let high = number("cadencehigh") else { return nil }
      return Int(((low + high) / 2).rounded())
    }

    /// Text events in a time window, timed from `start`; also how many fell outside every window.
    func cues(within window: Range<Int>, from start: Int = 0) -> ([WorkoutCue], Int) {
      var cues: [WorkoutCue] = [], outside = 0
      for event in children where event.name == "textevent" {
        let offset = event.seconds("timeoffset") ?? 0
        let message = event.attributes["message"] ?? event.text
        guard window.contains(offset) else {
          outside += 1
          continue
        }
        cues.append(WorkoutCue(offsetSec: offset - start, text: message))
      }
      return (cues, outside)
    }
  }

  static func parse(_ data: Data, fileName: String) throws -> Node {
    let builder = Builder()
    let parser = XMLParser(data: data)
    parser.delegate = builder
    guard parser.parse(), let root = builder.root else {
      let line = parser.lineNumber
      throw WorkoutImportError.unreadable(fileName: fileName, format: .zwo,
                                          reason: line > 0 ? "its XML is broken at line \(line)" : "its XML is broken")
    }
    return root
  }

  private final class Builder: NSObject, XMLParserDelegate {
    var root: Node?
    private var stack: [Node] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
      let node = Node(name: elementName, attributes: attributes)
      stack.last?.children.append(node)
      if stack.isEmpty { root = node }
      stack.append(node)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
      stack.last?.text = stack.last?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      stack.removeLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.text += string }
  }
}
