import Foundation
import Testing
@testable import ZephyrKit

/// A scripted ride's sensor readings through `RideSensors`, for `SimTrainerFeelGoldenTests`: dropouts, a cadence
/// sensor, power match learning and resends.
enum SimRideSensorsGolden {
  static func cases(_ random: inout Golden.Seeded) -> [Golden.Case] {
    var out: [Golden.Case] = []
    for usesMeter in [true, false] {
      var sensors = RideSensors(usesPowerMeter: usesMeter)
      var steps: [[String: AnyEncodable]] = []
      var t = 0.0, revs: UInt16 = 65_530, ticks: UInt16 = 65_000, csRevs: UInt16 = 10, csTicks: UInt16 = 100
      var target = 220
      for i in 0..<240 {
        t += 0.5
        var step = goldenObject(["t": t])
        let meterOn = !(60...75).contains(i), trainerOn = !(150...158).contains(i), csOn = i > 30 && !(190...200).contains(i)
        if trainerOn, i % 2 == 0 {
          let power = Double(target) + (random.unit() - 0.5) * 14, cadence: Double? = i % 9 == 0 ? nil : 88 + random.unit() * 4
          sensors.trainer(power: power, cadence: cadence, at: t)
          step["trainer"] = AnyEncodable([AnyEncodable(power), AnyEncodable(cadence)])
        }
        if meterOn {
          revs &+= 1
          ticks &+= UInt16(650 + random.int(0...60))
          let power = Double(target) - 9 + (random.unit() - 0.5) * 10
          let crank = i % 5 == 0 ? nil : CrankEvent(revolutions: revs, eventTime: ticks)
          sensors.powerMeter(CyclingPower.Measurement(power: power, crank: crank), at: t)
          step["meter"] = AnyEncodable(goldenObject(["power": power, "crank": crank.map { [Int($0.revolutions), Int($0.eventTime)] }]))
        }
        if csOn {
          csRevs &+= UInt16(i % 3 == 0 ? 0 : 1)
          csTicks &+= UInt16(700 + random.int(0...40))
          sensors.cadenceSensor(CyclingSpeedCadence.Measurement(crank: CrankEvent(revolutions: csRevs, eventTime: csTicks)), at: t)
          step["cadenceSensor"] = AnyEncodable([Int(csRevs), Int(csTicks)])
        }
        if i == 120 { sensors.forget(.powerMeter); step["forget"] = AnyEncodable("powerMeter") }
        if i == 210 { sensors.forget(.cadenceSensor); step["forget"] = AnyEncodable("cadenceSensor") }
        if i == 225 { sensors.forget(.trainer); step["forget"] = AnyEncodable("trainer") }
        if i == 170 || i == 180 { sensors.pauseMatch(i == 170); step["pause"] = AnyEncodable(i == 170) }
        if i % 50 == 10 {
          target = [220, 260, 150, 300, 240][i / 50 % 5]
          let watts: Int? = i == 110 ? nil : target
          step["setTarget"] = AnyEncodable(goldenObject(["watts": watts, "written": sensors.setTarget(watts, at: t)]))
        } else {
          step["resend"] = AnyEncodable(sensors.resend(at: t))
        }
        let power = sensors.power(at: t), cadence = sensors.cadence(at: t)
        step["power"] = AnyEncodable(power.map { [AnyEncodable($0.watts), AnyEncodable($0.source.rawValue)] })
        step["cadence"] = AnyEncodable(cadence.map { [AnyEncodable($0.rpm), AnyEncodable($0.source.rawValue)] })
        step["matches"] = AnyEncodable(sensors.matches(at: t))
        step["offset"] = AnyEncodable(sensors.match.offset)
        steps.append(step)
      }
      out.append(Golden.Case("ride-sensors-\(usesMeter ? "meter" : "trainer")", input: usesMeter, output: steps))
    }
    return out
  }
}
