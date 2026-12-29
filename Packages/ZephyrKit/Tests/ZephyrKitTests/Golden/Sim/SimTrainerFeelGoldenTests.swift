import Foundation
import Testing
@testable import ZephyrKit

/// The trainer's feel of the road, virtual gears, the smart fan, power match and ride sensors as ZephyrKit has them:
/// the Rust `trainer` module's parity.
@Suite struct SimTrainerFeelGoldenTests {
  @Test func feel() throws {
    var felt: [[String: AnyEncodable]] = []
    for difficulty in [-0.5, 0, 0.25, 0.5, 1, 1.4] {
      for descent in [-1, 0, 0.5, 1, 2] {
        let feel = TrainerFeel(difficulty: difficulty, descentShare: descent)
        let grades = stride(from: -0.2, through: 0.2, by: 0.0125).map { $0 }
        felt.append(goldenObject(["difficulty": difficulty, "descentShare": descent, "grades": grades,
                                  "felt": grades.map(feel.feltGrade)]))
      }
    }
    var roads: [[String: AnyEncodable]] = []
    for id in SimRouteGoldenTests.routeIDs {
      let route = SimRouteGoldenTests.route(id)
      let ds = stride(from: -20.0, to: route.lengthM + 300, by: route.lengthM / 151).map { $0 }
      roads.append(goldenObject(["route": id, "d": ds,
                                 "plain": ds.map { TrainerFeel(steadyClimb: false).roadGrade(on: route, at: $0) },
                                 "steady": ds.map { TrainerFeel(steadyClimb: true).roadGrade(on: route, at: $0) }]))
    }
    var gears: [[String: AnyEncodable]] = []
    for gear in [-3, 1, 5, 12, 13, 20, 24, 30] {
      for cadence in [nil, -10, 0, 60, 90, 120] as [Double?] {
        for felt in [-0.05, -0.01, 0, 0.03, 0.08, 0.2] {
          gears.append(goldenObject(["gear": gear, "cadence": cadence, "felt": felt,
                                     "low": VirtualGears.trainerGrade(felt: felt, gear: gear, cadence: cadence, crr: 0.004, draft: 0, massKg: 83),
                                     "drafted": VirtualGears.trainerGrade(felt: felt, gear: gear, cadence: cadence, crr: 0.011, draft: 0.4, massKg: 61),
                                     "ratio": VirtualGears(gear: gear).ratio]))
        }
      }
    }
    var random = Golden.Seeded(state: 0x6EA2)
    var shifting = VirtualGears(), shifts: [[Int]] = []
    var average = CadenceAverage(), averages: [[String: AnyEncodable]] = []
    for _ in 0..<60 {
      let steps = random.int(-4...4)
      shifting.shift(by: steps)
      shifts.append([steps, shifting.gear])
      let cadence: Double? = random.chance(0.15) ? nil : 50 + random.unit() * 60
      average.add(cadence)
      averages.append(goldenObject(["in": cadence, "out": average.value]))
    }
    var roadFeel: [[String: AnyEncodable]] = []
    for on in [true, false] {
      for strength in [0.5, 1.25] {
        let feel = TrainerFeel(roadFeel: on, roadFeelStrength: strength)
        for surface in RoadSurface.allCases {
          let r = feel.roadFeel(on: surface, speed: 7)
          roadFeel.append(goldenObject(["on": on, "strength": strength, "surface": SimJSON.surface(surface),
                                        "out": [AnyEncodable(SimJSON.surface(r.surface)), AnyEncodable(r.intensity)]]))
        }
      }
    }
    try SimGolden.check("trainer-feel", [
      Golden.Case("felt-grade", input: "TrainerFeel.feltGrade", output: felt),
      Golden.Case("road-grade", input: "TrainerFeel.roadGrade", output: roads),
      Golden.Case("trainer-grade", input: "VirtualGears.trainerGrade", output: gears),
      Golden.Case("shift", input: "VirtualGears.shift", output: shifts),
      Golden.Case("cadence-average", input: "CadenceAverage", output: averages),
      Golden.Case("road-feel", input: "TrainerFeel.roadFeel", output: roadFeel),
    ])
  }

  static func settings(_ s: FanSettings) -> [String: AnyEncodable] {
    goldenObject(["mode": s.mode.rawValue, "fixedPercent": s.fixedPercent, "startKph": s.startKph, "fullKph": s.fullKph,
                  "lowestPercent": s.lowestPercent, "zonePercents": s.zonePercents, "pausePercent": s.pausePercent])
  }

  @Test func fan() throws {
    var custom = FanSettings()
    custom.startKph = 18
    custom.fullKph = 15
    custom.lowestPercent = 35
    custom.zonePercents = [10, 30, 50]
    var speeds: [[String: AnyEncodable]] = []
    for s in [FanSettings.standard, custom] {
      let kph = stride(from: 0.0, through: 60, by: 0.75).map { $0 }
      let hr = stride(from: 0.0, through: 200, by: 4).map { $0 }
      speeds.append(goldenObject(["settings": Self.settings(s), "kph": kph, "off": kph.map { s.percent(speedKph: $0) },
                                  "on": kph.map { s.percent(speedKph: $0, wasOn: true) }, "hr": hr,
                                  "byHeart": hr.map { s.percent(heartRate: $0, thresholdHeartRate: 168) },
                                  "noThreshold": s.percent(heartRate: 150, thresholdHeartRate: 0)]))
    }
    var random = Golden.Seeded(state: 0xFA2)
    var traces: [Golden.Case] = []
    for (k, mode) in FanMode.allCases.enumerated() {
      var settings = FanSettings()
      settings.mode = mode
      var director = FanDirector(settings: settings)
      var steps: [[String: AnyEncodable]] = []
      var t = 0.0, kph = 25.0, hr = 120.0
      for i in 0..<160 {
        t += i % 37 == 36 ? 3 : 1
        kph = max(0, kph + (random.unit() - 0.5) * 9)
        hr = max(60, min(195, hr + (random.unit() - 0.5) * 12))
        let paused = i % 50 > 44
        let heart: Double? = i % 23 == 0 ? nil : hr
        if i == 100 {
          var next = settings
          next.fixedPercent = 45
          next.mode = FanMode.allCases[(k + 1) % 4]
          director.use(next)
          steps.append(goldenObject(["use": Self.settings(next)]))
        }
        let out = i == 140 ? director.end() : director.update(speedKph: kph, heartRate: heart, thresholdHeartRate: 170, paused: paused, at: t)
        steps.append(goldenObject(["t": t, "kph": kph, "hr": heart, "paused": paused, "end": i == 140, "out": out, "sent": director.sent]))
      }
      traces.append(Golden.Case("director-\(mode.rawValue)", input: Self.settings(settings), output: steps))
    }
    try SimGolden.check("trainer-fan", [Golden.Case("percent", input: "FanSettings.percent", output: speeds)] + traces)
  }

  @Test func powerMatch() throws {
    var random = Golden.Seeded(state: 0x9A7C)
    var match = PowerMatch(), steps: [[String: AnyEncodable]] = []
    var t = 0.0, target: Int? = 200
    for i in 0..<200 {
      t += [0.5, 1, 1, 0.25][i % 4]
      if i % 40 == 0 { target = [200, 250, nil, 180, 300][i / 40 % 5] }
      match.setTarget(target, at: t)
      let trainer = Double(target ?? 0) + (random.unit() - 0.5) * 20, meter = trainer - 12 + (random.unit() - 0.5) * 16
      match.observe(trainer: trainer, meter: i % 31 == 0 ? 30 : meter, at: t)
      steps.append(goldenObject(["t": t, "target": target, "trainer": trainer, "meter": i % 31 == 0 ? 30 : meter,
                                 "offset": match.offset, "corrected": [match.corrected(0), match.corrected(200), match.corrected(400)]]))
    }
    try SimGolden.check("trainer-power-match", [Golden.Case("trace", input: "PowerMatch", output: steps)]
      + SimRideSensorsGolden.cases(&random))
  }
}
