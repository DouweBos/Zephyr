import Foundation
import Testing
@testable import ZephyrKit

/// The smart fan's speed and heart-rate curves; the engine's director and the Headwind's bytes are proved in Rust.
struct SmartFanTests {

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

}
