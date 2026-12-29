import Foundation

extension Fixtures {
  /// Ten weeks of watch readings up to `end`: steady HRV, resting HR and sleep with stages, then HRV dropping over the
  /// last four mornings, so readiness shows a below-normal HRV week.
  public static func healthReadings(endingAt end: Date = .now, calendar: Calendar = .training) -> HealthReadings {
    var rng = Random(state: 0x4EA1_7400)
    let today = calendar.startOfDay(for: end)
    var readings = HealthReadings()
    for back in (0..<70).reversed() {
      guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
      let dipped = back < 4
      for hour in [2.0, 5.5, 15.0] {
        let hrv = (dipped ? 44 : 62) * rng.range(0.9, 1.1) * (hour > 10 ? 0.8 : 1)
        readings.hrv.append(HealthSample(date: day.addingTimeInterval(hour * 3600), value: hrv.rounded(),
                                                source: "Apple Watch"))
      }
      readings.restingHeartRate.append(HealthSample(date: day.addingTimeInterval(8 * 3600),
                                                    value: (48 + rng.range(-1.5, 1.5) + (dipped ? 1 : 0)).rounded()))
      let asleep = rng.range(6.9, 8.0) * 3600
      readings.sleep.append(SleepNight(date: day.addingTimeInterval(7 * 3600), asleep: asleep,
                                       deep: asleep * rng.range(0.13, 0.18), rem: asleep * rng.range(0.2, 0.25)))
    }
    return readings
  }
}
