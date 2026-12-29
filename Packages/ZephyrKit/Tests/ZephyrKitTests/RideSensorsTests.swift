import Foundation
import Testing
@testable import ZephyrKit

/// Separate sensors: Cycling Power and CSC parsed from their bytes, cadence from crank events, which sensor supplies power
/// and cadence, and power match holding the meter on the ERG target.
struct RideSensorsTests {
  /// Cycling Power Measurement with pedal balance and crank data, as a dual-sided pedal sends it.
  static func cps(watts: UInt16, revolutions: UInt16, time: UInt16) -> Data {
    Data([0x21, 0x00, UInt8(watts & 0xFF), UInt8(watts >> 8), 0x64,
          UInt8(revolutions & 0xFF), UInt8(revolutions >> 8), UInt8(time & 0xFF), UInt8(time >> 8)])
  }

  /// CSC Measurement with wheel and crank data, as a combined speed and cadence sensor sends it.
  static func csc(revolutions: UInt16, time: UInt16) -> Data {
    Data([0x03, 0x10, 0x27, 0x00, 0x00, 0x00, 0x04,
          UInt8(revolutions & 0xFF), UInt8(revolutions >> 8), UInt8(time & 0xFF), UInt8(time >> 8)])
  }

  @Test func cyclingPowerParsesPowerAndCrankRevolutions() throws {
    let measurement = try #require(CyclingPower.parse(Self.cps(watts: 243, revolutions: 10_000, time: 0x8000)))
    #expect(measurement.power == 243)
    #expect(measurement.crank == CrankEvent(revolutions: 10_000, eventTime: 0x8000))
    // Power only (a trainer's CPS): no crank. Wheel data (bit 4) and torque (bit 2) are stepped over.
    #expect(try #require(CyclingPower.parse(Data([0x00, 0x00, 0xC8, 0x00]))).crank == nil)
    let withWheel = Data([0x34, 0x00, 0xC8, 0x00, 0x10, 0x00, 1, 0, 0, 0, 0, 8, 0x05, 0x00, 0x00, 0x04])
    #expect(try #require(CyclingPower.parse(withWheel)).crank == CrankEvent(revolutions: 5, eventTime: 0x0400))
    #expect(CyclingPower.parse(Data([0x20, 0x00])) == nil)
    #expect(FTMS.parseCyclingPower(Self.cps(watts: 243, revolutions: 1, time: 1)) == 243)
  }

  @Test func cscParsesCrankDataAfterWheelData() throws {
    #expect(try #require(CyclingSpeedCadence.parse(Self.csc(revolutions: 77, time: 0x1234))).crank
            == CrankEvent(revolutions: 77, eventTime: 0x1234))
    #expect(try #require(CyclingSpeedCadence.parse(Data([0x02, 0x4D, 0x00, 0x34, 0x12])))?.crank?.revolutions == 77)
    #expect(try #require(CyclingSpeedCadence.parse(Data([0x01, 1, 0, 0, 0, 0, 4]))).crank == nil, "a speed-only sensor")
    #expect(CyclingSpeedCadence.parse(Data([0x02, 0x4D])) == nil)
  }

  @Test func crankCadenceReadsRevolutionsOverTimeAcrossTheWrap() {
    var cadence = CrankCadence()
    cadence.add(CrankEvent(revolutions: 100, eventTime: 0), at: 0)
    #expect(cadence.value(at: 0) == nil, "one event is only a baseline")
    // One revolution in 683/1024 s: 90 rpm.
    cadence.add(CrankEvent(revolutions: 101, eventTime: 683), at: 0.7)
    #expect(abs((cadence.value(at: 0.7) ?? 0) - 89.96) < 0.05)
    // Both counters wrap: 0xFFFF → 1 is two revolutions, 0xFF00 → 0x0555 is 1621 ticks.
    var wrap = CrankCadence()
    wrap.add(CrankEvent(revolutions: 0xFFFF, eventTime: 0xFF00), at: 0)
    wrap.add(CrankEvent(revolutions: 0x0001, eventTime: 0x0555), at: 1.6)
    #expect(abs((wrap.value(at: 1.6) ?? 0) - 2 / (1621.0 / 1024) * 60) < 0.01)
    // The same event repeated: no new revolution, the cadence holds, then reads 0 once the cranks stand still.
    wrap.add(CrankEvent(revolutions: 0x0001, eventTime: 0x0555), at: 2.6)
    #expect((wrap.value(at: 2.6) ?? 0) > 70)
    #expect(wrap.value(at: 1.6 + CrankCadence.coastAfterS + 0.1) == 0)
    // A counter reset reads as an impossible cadence and is dropped.
    var reset = CrankCadence()
    reset.add(CrankEvent(revolutions: 10, eventTime: 1000), at: 0)
    reset.add(CrankEvent(revolutions: 400, eventTime: 1100), at: 1)
    #expect(reset.value(at: 1) == nil)
  }

  @Test func aCadenceSensorComesFirstThenThePowerMeterThenTheTrainer() throws {
    var sensors = RideSensors()
    sensors.trainer(power: 200, cadence: 84, at: 0)
    #expect(sensors.cadence(at: 0)?.source == .trainer)
    sensors.powerMeter(try #require(CyclingPower.parse(Self.cps(watts: 195, revolutions: 1, time: 0))), at: 0)
    sensors.powerMeter(try #require(CyclingPower.parse(Self.cps(watts: 195, revolutions: 2, time: 683))), at: 0.7)
    #expect(sensors.cadence(at: 0.7)?.source == .powerMeter)
    sensors.cadenceSensor(try #require(CyclingSpeedCadence.parse(Self.csc(revolutions: 1, time: 0))), at: 0.8)
    sensors.cadenceSensor(try #require(CyclingSpeedCadence.parse(Self.csc(revolutions: 2, time: 640))), at: 1.4)
    let cadence = try #require(sensors.cadence(at: 1.4))
    #expect(cadence.source == .cadenceSensor && cadence.rpm == 96)
    // The cadence sensor drops out: the meter's crank takes over while it still reads, then the trainer.
    sensors.trainer(power: 200, cadence: 84, at: 5)
    sensors.powerMeter(try #require(CyclingPower.parse(Self.cps(watts: 195, revolutions: 4, time: 683 * 3))), at: 5)
    #expect(sensors.cadence(at: 5)?.source == .powerMeter)
    sensors.forget(.powerMeter)
    #expect(sensors.cadence(at: 5)?.source == .trainer)
  }

  @Test func ridePowerComesFromTheChosenSourceAndFallsBackOnADropout() throws {
    let meter = try #require(CyclingPower.parse(Self.cps(watts: 190, revolutions: 1, time: 0)))
    var sensors = RideSensors(usesPowerMeter: true)
    sensors.trainer(power: 200, cadence: 90, at: 0)
    #expect(sensors.power(at: 0)?.source == .trainer)
    sensors.powerMeter(meter, at: 0)
    #expect(sensors.power(at: 0).map { ($0.watts, $0.source) } ?? (0, .trainer) == (190, .powerMeter))
    // The meter goes quiet past the dropout window: the trainer supplies power.
    sensors.trainer(power: 205, cadence: 90, at: 3.5)
    #expect(sensors.power(at: 3.5)?.source == .trainer && sensors.power(at: 3.5)?.watts == 205)
    // Turned off, the trainer supplies power even with the meter reading; with no trainer, the meter rides alone.
    sensors.powerMeter(meter, at: 4)
    sensors.usesPowerMeter = false
    #expect(sensors.power(at: 4)?.source == .trainer)
    var alone = RideSensors(usesPowerMeter: false)
    alone.powerMeter(meter, at: 0)
    #expect(alone.power(at: 0)?.source == .powerMeter)
    #expect(alone.power(at: 10) == nil)
  }

  /// Rides `seconds` of ERG with the trainer reading `trainerReads` times what the meter does.
  func ride(_ sensors: inout RideSensors, from start: Int, seconds: Int, meter: Double, trainerReads ratio: Double) {
    for second in start..<(start + seconds) {
      let t = Double(second)
      sensors.trainer(power: meter * ratio, cadence: 90, at: t)
      sensors.powerMeter(CyclingPower.Measurement(power: meter, crank: nil), at: t)
    }
  }

  @Test func powerMatchMovesTheTargetByTheSmoothedOffset() {
    var sensors = RideSensors()
    ride(&sensors, from: 0, seconds: 2, meter: 190, trainerReads: 200.0 / 190)
    #expect(sensors.setTarget(200, at: 2) == 200, "nothing learned yet")
    // Settling: the first five seconds after a new target teach nothing.
    ride(&sensors, from: 2, seconds: 5, meter: 190, trainerReads: 200.0 / 190)
    #expect(sensors.match.offset == nil)
    ride(&sensors, from: 7, seconds: 30, meter: 190, trainerReads: 200.0 / 190)
    #expect(abs((sensors.match.offset ?? 0) - 10) < 0.01)
    #expect(sensors.resend(at: 37) == 210, "the trainer holds 210 for the meter to read 200")
    #expect(sensors.resend(at: 37) == nil, "written once")
    // One second's spike moves the offset a twentieth of the way.
    sensors.trainer(power: 300, cadence: 90, at: 38)
    sensors.powerMeter(CyclingPower.Measurement(power: 190, crank: nil), at: 38)
    #expect(abs((sensors.match.offset ?? 0) - (10 + 100 / PowerMatch.smoothingS)) < 0.01)
    #expect(sensors.resend(at: 38) == 215)
  }

  @Test func zeroOffsetCalibrationIsAskedAndItsAnswerRead() {
    #expect(CyclingPower.startOffsetCompensation == Data([0x0C]))
    #expect(CyclingPower.parseCalibration(Data([0x20, 0x0C, 0x01, 0x2C, 0x03])) == .done(offset: 812))
    #expect(CyclingPower.parseCalibration(Data([0x20, 0x0C, 0x01, 0xF6, 0xFF])) == .done(offset: -10), "a signed offset")
    #expect(CyclingPower.parseCalibration(Data([0x20, 0x0C, 0x01])) == .done(offset: nil))
    #expect(CyclingPower.parseCalibration(Data([0x20, 0x0C, 0x02])) == .failed(.notSupported))
    #expect(CyclingPower.parseCalibration(Data([0x20, 0x0C, 0x04])) == .failed(.refused))
    #expect(CyclingPower.parseCalibration(Data([0x20, 0x04, 0x01])) == nil, "another request's answer")
  }

  @Test func powerMatchPausesThroughIntervalsOfThirtySecondsOrLess() throws {
    var sensors = RideSensors()
    _ = sensors.setTarget(200, at: 0)
    ride(&sensors, from: 0, seconds: 40, meter: 190, trainerReads: 200.0 / 190)
    #expect(sensors.resend(at: 39) == 210)
    let learned = try #require(sensors.match.offset)
    // A 30 s rep: the plain target, nothing learned however far the two disagree, the offset kept.
    sensors.pauseMatch(true)
    #expect(sensors.setTarget(400, at: 40) == 400)
    ride(&sensors, from: 40, seconds: 30, meter: 360, trainerReads: 400.0 / 360)
    #expect(sensors.match.offset == learned && sensors.resend(at: 69) == nil && !sensors.matches(at: 69))
    // Back on a long step the correction returns.
    sensors.pauseMatch(false)
    #expect(sensors.setTarget(200, at: 70) == 200 + Int(learned.rounded()))

    // Paused on the same target, the plain one goes back on the next resend.
    sensors.pauseMatch(true)
    #expect(sensors.resend(at: 71) == 200)

    TestCatalog.load()
    let template = try #require(WorkoutLibrary.all.first { $0.id == "vo2-3015-3x13" })
    var player = WorkoutPlayer(template: template, ftp: 250)
    while let current = player.current, current.durationSec > PowerMatch.shortIntervalS || player.ergWatts == nil {
      #expect(!player.pausesPowerMatch)
      player.skipInterval()
    }
    #expect(player.pausesPowerMatch, "a 30/15 rep pauses it")
    player.toggleErg()
    #expect(!player.pausesPowerMatch, "nothing to match off ERG")
  }

  @Test func powerMatchIsCappedAndLetsGoWhenTheMeterDropsOut() {
    var sensors = RideSensors()
    _ = sensors.setTarget(200, at: 0)
    ride(&sensors, from: 0, seconds: 40, meter: 140, trainerReads: 200.0 / 140)
    #expect(sensors.resend(at: 39) == 230, "60 W off is capped at 15% of the target")
    // The quiet meter's last reading, still inside the dropout window, teaches nothing beside the trainer riding on.
    let learned = sensors.match.offset
    for time in [40.5, 41.5, 42.5] { sensors.trainer(power: 260, cadence: 90, at: time) }
    #expect(sensors.match.offset == learned)
    // The meter drops out: the plain target goes back at once and ride power is the trainer's.
    sensors.trainer(power: 200, cadence: 90, at: 43.5)
    #expect(!sensors.matches(at: 43.5))
    #expect(sensors.resend(at: 43.5) == 200)
    #expect(sensors.power(at: 43.5)?.source == .trainer)
    // Back again, the learned offset still holds; turned off, the target is the workout's.
    ride(&sensors, from: 44, seconds: 1, meter: 140, trainerReads: 200.0 / 140)
    #expect(sensors.resend(at: 44) == 230)
    sensors.usesPowerMeter = false
    #expect(sensors.resend(at: 44) == 200)
    #expect(sensors.setTarget(nil, at: 45) == nil && sensors.resend(at: 46) == nil, "SIM and free ride are never matched")
  }

  @Test func theRideIsCreditedToTheSourceThatSuppliedMostOfItsPower() throws {
    let meter = PowerSource(kind: .powerMeter, name: "Assioma DUO"), trainer = PowerSource(kind: .trainer, name: "KICKR CORE")
    var recorder = RideRecorder(startDate: Date(timeIntervalSince1970: 1_767_000_000))
    for second in 0..<120 { recorder.record(power: 200, heartRate: 140, cadence: 90, source: second < 100 ? meter : trainer) }
    #expect(recorder.powerSource == meter)
    let activity = recorder.activity(name: "Ride", sessionID: nil, ftp: 250, profile: Fixtures.athlete)
    #expect(activity.powerSource == meter)
    let decoded = try JSONDecoder().decode(Activity.self, from: JSONEncoder().encode(activity))
    #expect(decoded.powerSource == meter)
    var tie = RideRecorder()
    tie.record(power: 200, heartRate: nil, cadence: nil, source: meter)
    tie.record(power: 200, heartRate: nil, cadence: nil, source: trainer)
    #expect(tie.powerSource == trainer)
  }
}
