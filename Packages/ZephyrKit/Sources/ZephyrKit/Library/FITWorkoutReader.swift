import Foundation

/// FIT workout files (file type 5): a `workout` message with the name, description and sport, and one `workout_step`
/// per step. Power targets are a zone (1–7) or a custom range in % of FTP (0–1000) or watts plus 1000; heart rate, cadence
/// and open targets become free rides; repeat steps fold the steps since their start into `Nx(…)`.
enum FITWorkoutReader {
  enum Global: UInt16 { case fileID = 0, workout = 26, workoutStep = 27 }

  enum StepField: UInt8 {
    case name = 0, durationType = 1, durationValue = 2, targetType = 3, targetValue = 4, customLow = 5, customHigh = 6
    case intensity = 7, notes = 8, secondaryTargetType = 19, secondaryTargetValue = 20, secondaryCustomLow = 21
    case secondaryCustomHigh = 22, messageIndex = 254
  }

  /// Coggan's bands for a power zone target, as Zephyr writes them ([Power zones]); zone 1 and 7 get a riding range.
  static let powerZones: [Int: (Double, Double)] = [
    1: (0.45, 0.55), 2: (0.56, 0.75), 3: (0.76, 0.90), 4: (0.91, 1.05), 5: (1.06, 1.20), 6: (1.21, 1.49), 7: (1.50, 1.70)
  ]
  /// Expected power for a heart-rate zone (Friel's five on threshold heart rate), ridden as a free ride.
  static let heartRateEffort: [Int: Double] = [1: 0.50, 2: 0.65, 3: 0.80, 4: 0.92, 5: 1.02]
  /// Length given to a step that runs until the lap button: ten minutes to warm up or cool down, five otherwise.
  static let openWarmupSec = 600, openStepSec = 300
  /// Distance steps are timed at an indoor speed of 30 km/h.
  static let assumedSpeedMS = 30 / 3.6

  static func read(_ data: Data, fileName: String, context: WorkoutImportContext) throws -> WorkoutImporter.Parsed {
    let messages = try decode(data, fileName: fileName)
    let workout = messages.first { $0.global == Global.workout.rawValue }
    // Sport 2 is cycling, 0 generic; anything else is another sport's workout.
    if let sport = workout?.int(4), sport != 0, sport != 2 {
      throw WorkoutImportError.notCycling(fileName: fileName, sport: sportName(sport))
    }
    var parsed = WorkoutImporter.Parsed(name: workout?.string(8), description: workout?.string(17))
    let steps = messages.filter { $0.global == Global.workoutStep.rawValue }
    // Each entry is a piece and the message index it starts at, so a repeat can gather the pieces since its start.
    var built: [(start: Int, piece: Piece)] = []
    for (order, message) in steps.enumerated() {
      let index = message.int(StepField.messageIndex.rawValue).map(Int.init) ?? order
      let durationType = message.int(StepField.durationType.rawValue) ?? 0
      let label = "Step \(index + 1)"
      if (6...13).contains(durationType) || (17...18).contains(durationType) {
        let from = Int(message.int(StepField.durationValue.rawValue) ?? -1)
        let split = built.firstIndex { $0.start >= from } ?? built.count
        guard from >= 0, from < index, split < built.count else {
          parsed.notes.append("\(label) repeats steps that aren't there, so it was skipped.")
          continue
        }
        let inner = built[split...].map(\.piece)
        built.removeSubrange(split...)
        let count = repeatCount(message, type: durationType, inner: inner, label: label, notes: &parsed.notes)
        built.append((from, .repeated(count, inner)))
        continue
      }
      if let step = step(message, label: label, context: context, notes: &parsed.notes) {
        built.append((index, .step(step)))
        if givenOpenLength(message) { parsed.adjustedOpenSteps = true }
      }
    }
    parsed.pieces = built.map(\.piece)
    return parsed
  }

  /// The file's messages, refused unless it's an intact FIT workout file.
  private static func decode(_ data: Data, fileName: String) throws -> [FITDecoder.Message] {
    let messages: [FITDecoder.Message]
    do {
      messages = try FITDecoder.decode(data)
    } catch let error as FITDecoder.DecodeError {
      let reason = switch error {
      case .notFIT: "it doesn't start like a FIT file"
      case .truncated: "it ends early"
      case .badChecksum: "it's damaged (its checksum doesn't match)"
      case .undefinedMessage: "a message has no definition"
      }
      throw WorkoutImportError.unreadable(fileName: fileName, format: .fit, reason: reason)
    }
    guard messages.first(where: { $0.global == Global.fileID.rawValue })?.int(0) == 5 else {
      throw WorkoutImportError.notAWorkout(fileName: fileName)
    }
    return messages
  }

  private static func repeatCount(_ message: FITDecoder.Message, type: Int64, inner: [Piece], label: String,
                                  notes: inout [String]) -> Int {
    let value = message.int(StepField.targetValue.rawValue) ?? 1
    let block = max(1, inner.reduce(0) { $0 + $1.durationSec })
    switch type {
    case 6: return max(1, Int(value))
    case 7:
      let count = max(1, Int((Double(value) / 1000 / Double(block)).rounded()))
      notes.append("\(label) repeats for \(minutes(Int(value / 1000))): \(count) time\(count == 1 ? "" : "s") here.")
      return count
    case 8:
      let seconds = Double(value) / 100 / assumedSpeedMS
      let count = max(1, Int((seconds / Double(block)).rounded()))
      notes.append("\(label) repeats for a distance, timed at 30 km/h: \(count) time\(count == 1 ? "" : "s") here.")
      return count
    default:
      notes.append("\(label) repeats until a heart-rate or power condition, which Zephyr can't watch for: ridden once here.")
      return 1
    }
  }

  private static func step(_ message: FITDecoder.Message, label: String, context: WorkoutImportContext,
                           notes: inout [String]) -> WorkoutStep? {
    let intensity = message.int(StepField.intensity.rawValue) ?? 0
    let duration = duration(message, intensity: intensity, label: label, notes: &notes)
    guard duration > 0 else { return nil }

    let freeEffort = intensity == 1 || intensity == 4 ? 0.50 : intensity == 2 || intensity == 3 ? 0.55 : WorkoutImporter.freeRideEffort
    var step = WorkoutStep(kind: .steady, durationSec: duration, powerLow: freeEffort, freeRide: true)
    var cues = [message.string(StepField.name.rawValue), message.string(StepField.notes.rawValue)].compactMap(\.self)
    if let cue = applyTarget(message, to: &step, label: label, context: context, notes: &notes) { cues.append(cue) }
    if message.int(StepField.secondaryTargetType.rawValue) == 3 {
      step.cadence = cadence(low: message.int(StepField.secondaryCustomLow.rawValue),
                             high: message.int(StepField.secondaryCustomHigh.rawValue))
    }
    step.cues = cues.isEmpty ? [] : [WorkoutCue(text: cues.joined(separator: ". "))]
    return step
  }

  /// A step that runs until lap or a condition Zephyr can't watch for, so it's ridden at the open length.
  static func givenOpenLength(_ message: FITDecoder.Message) -> Bool {
    let hasValue = message.int(StepField.durationValue.rawValue) != nil
    switch message.int(StepField.durationType.rawValue) ?? 0 {
    case 0, 28, 1: return !hasValue
    default: return true
    }
  }

  private static func duration(_ message: FITDecoder.Message, intensity: Int64, label: String, notes: inout [String]) -> Int {
    let value = message.int(StepField.durationValue.rawValue)
    let open = intensity == 2 || intensity == 3 ? openWarmupSec : openStepSec
    switch message.int(StepField.durationType.rawValue) ?? 0 {
    case 0 where value != nil, 28 where value != nil: return Int((Double(value!) / 1000).rounded())
    case 1 where value != nil:
      let duration = Int((Double(value!) / 100 / assumedSpeedMS).rounded())
      notes.append("\(label) is \(distance(value!)), timed at 30 km/h: \(minutes(duration)) here.")
      return duration
    case 5:
      notes.append("\(label) runs until you press lap; it's \(minutes(open)) here.")
    default:
      notes.append("\(label) ends on a heart-rate, power or calorie condition Zephyr can't watch for; it's \(minutes(open)) here.")
    }
    return open
  }

  /// Power holds in ERG; heart rate, cadence and anything else ride free. Returns a cue naming a heart-rate target.
  private static func applyTarget(_ message: FITDecoder.Message, to step: inout WorkoutStep, label: String,
                                  context: WorkoutImportContext, notes: inout [String]) -> String? {
    let target = message.int(StepField.targetType.rawValue) ?? 2
    let (low, high) = (message.int(StepField.customLow.rawValue), message.int(StepField.customHigh.rawValue))
    let targetValue = message.int(StepField.targetValue.rawValue) ?? 0
    switch target {
    case 4, 7, 8, 9, 10:
      if let (lower, upper) = power(zone: targetValue, low: low, high: high, ftp: context.ftp) {
        step = WorkoutStep(kind: .steady, durationSec: step.durationSec, powerLow: lower.wholePercent, powerHigh: upper.wholePercent)
      } else {
        notes.append("\(label)'s power target couldn't be read; it's a free ride here.")
      }
    case 1, 13:
      if let (effort, cue) = heartRate(zone: targetValue, low: low, high: high, context: context) {
        step.powerLow = effort
        step.powerHigh = effort
        notes.append("\(label) has a heart-rate target; it's a free ride at an expected \(Int((effort * 100).rounded()))%.")
        return cue
      } else {
        notes.append("\(label)'s heart-rate target couldn't be read; it's a free ride here.")
      }
    case 3: step.cadence = cadence(low: low, high: high)
    case 2: break
    default: notes.append("\(label)'s \(targetName(target)) target can't be held on a trainer; it's a free ride here.")
    }
    return nil
  }

  /// Zone 1–7 when there's no custom range; custom values up to 1000 are % of FTP, above it watts plus 1000.
  private static func power(zone: Int64, low: Int64?, high: Int64?, ftp: Double) -> (Double, Double)? {
    func share(_ raw: Int64) -> Double? {
      raw > 1000 ? (ftp > 0 ? Double(raw - 1000) / ftp : nil) : Double(raw) / 100
    }
    if let low, let high, low > 0 || high > 0, let lower = share(low), let upper = share(high) {
      return (min(lower, upper), max(lower, upper))
    }
    return powerZones[Int(zone)]
  }

  /// A zone 1–5, or a custom range: up to 100 is % of max heart rate, above it beats plus 100.
  private static func heartRate(zone: Int64, low: Int64?, high: Int64?, context: WorkoutImportContext) -> (Double, String)? {
    func bpm(_ raw: Int64) -> Double { raw > 100 ? Double(raw - 100) : Double(raw) / 100 * Double(context.maxHeartRate) }
    if let low, let high, low > 0 || high > 0 {
      let lower = bpm(min(low, high)), upper = bpm(max(low, high))
      let fraction = (lower + upper) / 2 / context.thresholdHeartRate
      let zone = HeartRateZones.all.last { fraction >= $0.lower }?.index ?? 1
      return (heartRateEffort[zone] ?? WorkoutImporter.freeRideEffort, "Heart rate \(Int(lower.rounded()))–\(Int(upper.rounded())) bpm")
    }
    guard let effort = heartRateEffort[Int(zone)] else { return nil }
    return (effort, "Heart rate zone \(zone)")
  }

  private static func cadence(low: Int64?, high: Int64?) -> Int? {
    switch (low, high) {
    case let (low?, high?) where low > 0 && high > 0: Int((Double(low + high) / 2).rounded())
    case let (value?, _) where value > 0, let (_, value?) where value > 0: Int(value)
    default: nil
    }
  }

  private static func minutes(_ seconds: Int) -> String {
    seconds < 60 ? "\(seconds) s" : seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds / 60) min \(seconds % 60) s"
  }

  private static func distance(_ centimetres: Int64) -> String {
    let km = Double(centimetres) / 100_000
    return km >= 1 ? String(format: "%.1f km", km) : "\(Int((Double(centimetres) / 100).rounded())) m"
  }

  private static func sportName(_ sport: Int64) -> String {
    switch sport {
    case 1: "running"
    case 5: "swimming"
    case 11: "walking"
    case 10: "training"
    default: "non-cycling"
    }
  }

  private static func targetName(_ type: Int64) -> String {
    switch type {
    case 0, 12: "speed"
    case 5: "grade"
    case 6: "resistance"
    case 11: "swim stroke"
    default: "unknown"
    }
  }
}
