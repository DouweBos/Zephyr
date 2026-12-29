import Foundation
import Testing
@testable import ZephyrKit

/// The smart fan: the Headwind's command bytes, the speed and heart-rate curves, and the director smoothing the writes.
struct SmartFanTests {
  @Test func headwindCommandsEnterManualModeBeforeASpeedAndOffTurnsItOff() {
    #expect(Headwind.commands(for: 45, from: nil) == [Data([0x04, 0x04, 0, 0]), Data([0x02, 45, 0, 0])])
    #expect(Headwind.commands(for: 45, from: .off) == [Data([0x04, 0x04, 0, 0]), Data([0x02, 45, 0, 0])])
    #expect(Headwind.commands(for: 60, from: .manual) == [Data([0x02, 60, 0, 0])])
    #expect(Headwind.commands(for: 0, from: .manual) == [Data([0x04, 0x01, 0, 0])])
    #expect(Headwind.speed(140) == Data([0x02, 100, 0, 0]))
    #expect(Headwind.parseState(Data([0xFD, 0x01, 0x14, 0x04])) == Headwind.State(percent: 20, mode: .manual))
    #expect(Headwind.parseState(Data([0xFE, 0x02, 0x01, 0x14])) == nil, "an acknowledgement isn't the state")
    #expect(Headwind.isHeadwind(named: "HEADWIND A86B") && Headwind.isHeadwind(named: "Headwind 1") && !Headwind.isHeadwind(named: "KICKR"))
  }

  @Test func followSpeedIsOffBelowTheStartAndFullAtTheTop() {
    let settings = FanSettings.standard
    #expect(settings.percent(speedKph: 8) == 0)
    #expect(settings.percent(speedKph: 10) == 20)
    #expect(settings.percent(speedKph: 27.5) == 60)
    #expect(settings.percent(speedKph: 45) == 100 && settings.percent(speedKph: 70) == 100)
    // A running fan stays on through the 2 km/h band under the start.
    #expect(settings.percent(speedKph: 8.5, wasOn: true) == 20 && settings.percent(speedKph: 7.5, wasOn: true) == 0)
  }

  @Test func followHeartRateGivesEachZoneItsPercent() {
    let settings = FanSettings.standard
    // Threshold 170: Z1 under 81%, Z2 to 90%, Z3 to 94%, Z4 to 100%, Z5 above.
    #expect(settings.percent(heartRate: 120, thresholdHeartRate: 170) == 20)
    #expect(settings.percent(heartRate: 145, thresholdHeartRate: 170) == 40)
    #expect(settings.percent(heartRate: 156, thresholdHeartRate: 170) == 60)
    #expect(settings.percent(heartRate: 165, thresholdHeartRate: 170) == 80)
    #expect(settings.percent(heartRate: 175, thresholdHeartRate: 170) == 100)
    #expect(settings.percent(heartRate: 0, thresholdHeartRate: 170) == 0)
  }

  @Test func theDirectorStepsUpPromptlyHoldsBeforeSteppingDownAndIgnoresSmallChanges() {
    var director = FanDirector()
    var writes: [Int: Int] = [:]
    func ride(_ kph: Double, from: Int, to: Int) {
      for second in from...to {
        if let percent = director.update(speedKph: kph, heartRate: nil, thresholdHeartRate: 170, at: Double(second)) {
          writes[second] = percent
        }
      }
    }
    ride(30, from: 0, to: 20)
    #expect(writes[0] == 66, "the first second writes at once")
    #expect(writes.count == 1, "steady speed writes nothing more")
    writes = [:]
    // A small wobble (31 km/h is 3 points more) is ignored.
    ride(31, from: 21, to: 40)
    #expect(writes.isEmpty)
    // Faster: up within a few seconds as the smoothed speed climbs, never twice in 2 s.
    ride(45, from: 41, to: 60)
    let ups = writes.keys.sorted()
    #expect(writes[ups.last!] == 100 && ups.first! <= 43)
    #expect(zip(ups, ups.dropFirst()).allSatisfy { $1 - $0 >= 2 })
    writes = [:]
    // Slower: nothing for 10 s, then down.
    ride(20, from: 61, to: 90)
    let firstDown = writes.keys.min()!
    #expect(firstDown >= 71, "held \(firstDown - 61) s")
    #expect(abs((director.sent ?? 0) - FanSettings.standard.percent(speedKph: 20)) < FanDirector.deadbandPercent)
  }

  @Test func pauseGoesLowAtOnceAndTheEndTurnsTheFanOff() {
    var director = FanDirector()
    #expect(director.update(speedKph: 40, heartRate: nil, thresholdHeartRate: 170, at: 0) == 89)
    #expect(director.update(speedKph: 0, heartRate: nil, thresholdHeartRate: 170, paused: true, at: 0.5) == 10)
    #expect(director.update(speedKph: 0, heartRate: nil, thresholdHeartRate: 170, paused: true, at: 1) == nil)
    #expect(director.end() == 0 && director.sent == nil)
  }

  @Test func aNewModeTakesEffectAtOnce() {
    var director = FanDirector()
    _ = director.update(speedKph: 30, heartRate: 150, thresholdHeartRate: 170, at: 0)
    var settings = FanSettings.standard
    settings.mode = .fixed
    settings.fixedPercent = 35
    director.use(settings)
    #expect(director.update(speedKph: 30, heartRate: 150, thresholdHeartRate: 170, at: 0.5) == 35)
    settings.mode = .heartRate
    director.use(settings)
    #expect(director.update(speedKph: 30, heartRate: 150, thresholdHeartRate: 170, at: 1) == 40)
    settings.mode = .off
    director.use(settings)
    #expect(director.update(speedKph: 30, heartRate: 150, thresholdHeartRate: 170, at: 1.5) == 0)
  }
}
