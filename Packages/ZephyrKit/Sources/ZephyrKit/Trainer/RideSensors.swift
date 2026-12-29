import Foundation

/// What supplied a ride's power: the trainer or a power meter on the bike, by name.
nonisolated public struct PowerSource: Codable, Hashable, Sendable {
  public enum Kind: String, Codable, Sendable { case trainer, powerMeter }
  public var kind: Kind
  public var name: String

  public init(kind: Kind, name: String) {
    self.kind = kind
    self.name = name
  }
}

/// A device a ride was recorded with, by name, for its FIT file's device info.
nonisolated public struct RideDevice: Codable, Hashable, Sendable {
  public enum Kind: String, Codable, Sendable { case trainer, powerMeter, cadence, heartRate }
  public var kind: Kind
  public var name: String

  public init(kind: Kind, name: String) {
    self.kind = kind
    self.name = name
  }

  public init(_ source: PowerSource) {
    self.init(kind: source.kind == .trainer ? .trainer : .powerMeter, name: source.name)
  }
}

/// The trainer, a power meter and a cadence sensor read together: which one supplies power and cadence each moment, and
/// the ERG target the trainer needs for the chosen power to land on the workout's (spec/engine/power-match.md).
nonisolated public struct RideSensors: Hashable, Sendable {
  /// The sensors read; the cadence names the one it came from.
  public enum Sensor: String, Hashable, Sendable { case cadenceSensor, powerMeter, trainer }

  /// A sensor silent this long has dropped out; its role falls back to the next source.
  public static let staleAfterS = 3.0
  /// Power match learns only from a trainer and meter reading this close in time: a meter going quiet keeps its last
  /// reading fresh for the dropout window, and pairing it with the trainer still riding would teach a wrong offset.
  public static let pairS = 1.0
  /// A corrected target is resent once it moves this much.
  public static let resendStepW = 2

  /// The rider's choice: a power meter, when one reads, supplies ride power.
  public var usesPowerMeter: Bool
  public private(set) var match = PowerMatch()
  /// Through a short interval the plain target goes to the trainer and nothing is learned; the offset is kept.
  public private(set) var matchPaused = false
  private var trainerPower: Reading?
  private var meterPower: Reading?
  private var trainerCadence: Reading?
  private var meterCrank = CrankCadence()
  private var meterCrankAt: TimeInterval?
  private var sensorCrank = CrankCadence()
  private var sensorCrankAt: TimeInterval?
  private var target: Int?
  private var written: Int?

  private struct Reading: Hashable, Sendable {
    var value: Double
    var at: TimeInterval
  }

  public init(usesPowerMeter: Bool = true) {
    self.usesPowerMeter = usesPowerMeter
  }

  /// The trainer's own reading (FTMS indoor bike data, or Cycling Power from a trainer without FTMS).
  public mutating func trainer(power: Double?, cadence: Double?, at time: TimeInterval) {
    if let power { trainerPower = Reading(value: power, at: time) }
    if let cadence { trainerCadence = Reading(value: cadence, at: time) }
    learn(at: time)
  }

  public mutating func powerMeter(_ measurement: CyclingPower.Measurement, at time: TimeInterval) {
    meterPower = Reading(value: measurement.power, at: time)
    if let crank = measurement.crank {
      meterCrank.add(crank, at: time)
      meterCrankAt = time
    }
    learn(at: time)
  }

  public mutating func cadenceSensor(_ measurement: CyclingSpeedCadence.Measurement, at time: TimeInterval) {
    guard let crank = measurement.crank else { return }
    sensorCrank.add(crank, at: time)
    sensorCrankAt = time
  }

  /// A sensor disconnected: its readings go at once rather than after `staleAfterS`.
  public mutating func forget(_ kind: Sensor) {
    switch kind {
    case .trainer: trainerPower = nil; trainerCadence = nil
    case .powerMeter: meterPower = nil; meterCrank = CrankCadence(); meterCrankAt = nil
    case .cadenceSensor: sensorCrank = CrankCadence(); sensorCrankAt = nil
    }
  }

  /// Ride power: the meter when chosen and reading, else the trainer, else a meter riding alone.
  public func power(at time: TimeInterval) -> (watts: Double, source: PowerSource.Kind)? {
    let meter = fresh(meterPower, at: time), trainer = fresh(trainerPower, at: time)
    if let meter, usesPowerMeter || trainer == nil { return (meter, .powerMeter) }
    if let trainer { return (trainer, .trainer) }
    return nil
  }

  /// Cadence: a cadence sensor first, then the power meter's crank, then the trainer's estimate.
  public func cadence(at time: TimeInterval) -> (rpm: Double, source: Sensor)? {
    if let at = sensorCrankAt, time - at <= Self.staleAfterS, let rpm = sensorCrank.value(at: time) { return (rpm, .cadenceSensor) }
    if let at = meterCrankAt, time - at <= Self.staleAfterS, let rpm = meterCrank.value(at: time) { return (rpm, .powerMeter) }
    return fresh(trainerCadence, at: time).map { ($0, .trainer) }
  }

  /// Whether power match moves the ERG target now: the meter is chosen, reading, beside a trainer, and not paused.
  public func matches(at time: TimeInterval) -> Bool {
    !matchPaused && usesPowerMeter && fresh(meterPower, at: time) != nil && fresh(trainerPower, at: time) != nil
  }

  /// Pauses matching through a short interval (`WorkoutPlayer.pausesPowerMatch`); `resend` then puts the plain target back.
  public mutating func pauseMatch(_ paused: Bool) {
    matchPaused = paused
  }

  /// The workout's ERG target (nil off ERG); returns what to write to the trainer now.
  public mutating func setTarget(_ watts: Int?, at time: TimeInterval) -> Int? {
    target = watts
    match.setTarget(watts, at: time)
    written = watts.map { matches(at: time) ? match.corrected($0) : $0 }
    return written
  }

  /// A corrected target to resend, once the offset (or a dropout) has moved it `resendStepW` from what was written.
  public mutating func resend(at time: TimeInterval) -> Int? {
    guard let target, let written else { return nil }
    let wanted = matches(at: time) ? match.corrected(target) : target
    // A dropout puts the plain target back exactly, however small the correction was.
    guard abs(wanted - written) >= Self.resendStepW || (wanted == target && written != target) else { return nil }
    self.written = wanted
    return wanted
  }

  private mutating func learn(at time: TimeInterval) {
    guard !matchPaused, let trainerPower, let meterPower, abs(trainerPower.at - meterPower.at) <= Self.pairS,
          let trainer = fresh(trainerPower, at: time), let meter = fresh(meterPower, at: time) else { return }
    match.observe(trainer: trainer, meter: meter, at: time)
  }

  private func fresh(_ reading: Reading?, at time: TimeInterval) -> Double? {
    guard let reading, time - reading.at <= Self.staleAfterS else { return nil }
    return reading.value
  }
}
