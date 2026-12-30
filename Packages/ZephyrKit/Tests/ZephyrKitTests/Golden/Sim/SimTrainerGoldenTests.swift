import Foundation
import Testing
@testable import ZephyrKit

/// Trainer and sensor bytes as ZephyrKit reads and writes them: the Rust `trainer` module's parity
/// (ftms, sensors, headwind, road feel, shifters, Zwift controllers).
@Suite struct SimTrainerGoldenTests {
  static func bytes(_ random: inout Golden.Seeded, _ count: Int) -> [UInt8] { (0..<count).map { _ in UInt8(random.int(0...255)) } }
  static func list(_ data: Data) -> [Int] { data.map(Int.init) }

  @Test func ftms() throws {
    var random = Golden.Seeded(state: 0xF7)
    var bike: [[String: AnyEncodable]] = []
    for flags in stride(from: 0, to: 1024, by: 3) {
      let payload = [UInt8(flags & 0xFF), UInt8(flags >> 8)] + Self.bytes(&random, random.int(0...26))
      let d = FTMS.parseBikeData(Data(payload))
      bike.append(goldenObject(["in": payload.map(Int.init), "speedKph": d?.speedKph, "cadence": d?.cadence, "power": d?.power,
                                "heartRate": d?.heartRate, "parsed": d != nil]))
    }
    bike.append(goldenObject(["in": [0x01], "parsed": FTMS.parseBikeData(Data([0x01])) != nil]))
    var heart: [[String: AnyEncodable]] = [], power: [[String: AnyEncodable]] = [], responses: [[String: AnyEncodable]] = []
    for k in 0..<60 {
      let h = Self.bytes(&random, k % 4)
      heart.append(goldenObject(["in": h.map(Int.init), "out": FTMS.parseHeartRate(Data(h))]))
      let p = Self.bytes(&random, k % 6)
      power.append(goldenObject(["in": p.map(Int.init), "out": FTMS.parseCyclingPower(Data(p))]))
      var r = Self.bytes(&random, k % 5)
      if k % 3 != 0, !r.isEmpty { r[0] = 0x80 }
      let parsed = FTMS.parseResponse(Data(r))
      responses.append(goldenObject(["in": r.map(Int.init), "opCode": parsed.map { Int($0.opCode) }, "success": parsed?.success]))
    }
    var commands: [[String: AnyEncodable]] = [
      goldenObject(["op": "requestControl", "out": Self.list(FTMS.Command.requestControl.data)]),
      goldenObject(["op": "reset", "out": Self.list(FTMS.Command.reset.data)]),
      goldenObject(["op": "start", "out": Self.list(FTMS.Command.start.data)]),
      goldenObject(["op": "stop", "out": Self.list(FTMS.Command.stop.data)]),
      goldenObject(["op": "pause", "out": Self.list(FTMS.Command.pause.data)]),
    ]
    for watts in [-50, 0, 1, 255, 256, 300, 1999, 2000, 2001, 40000] {
      commands.append(goldenObject(["op": "targetPower", "watts": watts, "out": Self.list(FTMS.Command.targetPower(watts).data)]))
    }
    for _ in 0..<80 {
      let wind = (random.unit() - 0.5) * 80, grade = (random.unit() - 0.4) * 8, crr = random.unit() * 0.04, cw = random.unit() * 3.2
      commands.append(goldenObject(["op": "simulation", "wind": wind, "grade": grade, "crr": crr, "cw": cw,
                                    "out": Self.list(FTMS.Command.simulation(windSpeed: wind, grade: grade, crr: crr, windResistance: cw).data)]))
    }
    for grade in [-0.2, -0.0201, 0, 0.00005, 0.000049, 0.0349, 0.1, 0.25] {
      commands.append(goldenObject(["op": "simulation", "wind": 0, "grade": grade, "crr": 0.004, "cw": 0.51,
                                    "out": Self.list(FTMS.Command.simulation(windSpeed: 0, grade: grade, crr: 0.004, windResistance: 0.51).data)]))
    }
    try SimGolden.check("trainer-ftms", [
      Golden.Case("bike-data", input: "parseBikeData", output: bike),
      Golden.Case("heart-rate", input: "parseHeartRate", output: heart),
      Golden.Case("cycling-power", input: "parseCyclingPower", output: power),
      Golden.Case("responses", input: "parseResponse", output: responses),
      Golden.Case("commands", input: "Command.data", output: commands),
    ])
  }

  static func crank(_ c: CrankEvent?) -> [Int]? { c.map { [Int($0.revolutions), Int($0.eventTime)] } }

  @Test func sensors() throws {
    var random = Golden.Seeded(state: 0xC5C)
    var power: [[String: AnyEncodable]] = [], csc: [[String: AnyEncodable]] = [], calibration: [[String: AnyEncodable]] = []
    for flags in 0..<64 {
      let p = [UInt8(flags), UInt8(random.int(0...1))] + Self.bytes(&random, random.int(0...16))
      let m = CyclingPower.parse(Data(p))
      power.append(goldenObject(["in": p.map(Int.init), "power": m?.power, "crank": Self.crank(m?.crank), "parsed": m != nil]))
    }
    for k in 0..<40 {
      let c = [UInt8(k % 4)] + Self.bytes(&random, random.int(0...12))
      let m = CyclingSpeedCadence.parse(Data(c))
      csc.append(goldenObject(["in": c.map(Int.init), "crank": Self.crank(m?.crank), "parsed": m != nil]))
      var b = Self.bytes(&random, k % 6)
      if k % 4 != 0, b.count >= 2 { b[0] = 0x20; b[1] = 0x0C }
      let out: String? = switch CyclingPower.parseCalibration(Data(b)) {
      case nil: nil
      case .running: "running"
      case .done(let offset): "done:\(offset.map(String.init) ?? "nil")"
      case .failed(let failure): "failed:\(failure)"
      }
      calibration.append(goldenObject(["in": b.map(Int.init), "out": out]))
    }
    // Cadence through wraps, repeats, glitches and coasting.
    var cadence = CrankCadence(), revs: UInt16 = 65_500, ticks: UInt16 = 64_000, time = 0.0
    var trace: [[String: AnyEncodable]] = []
    for k in 0..<120 {
      time += 0.25 + random.unit() * 0.75
      switch k % 17 {
      case 5, 6: break
      case 11: revs &+= 40
      case 13: time += 4
      default:
        revs &+= UInt16(random.int(0...2))
        ticks &+= UInt16(random.int(300...1200))
      }
      cadence.add(CrankEvent(revolutions: revs, eventTime: ticks), at: time)
      trace.append(goldenObject(["event": [Int(revs), Int(ticks)], "at": time, "rpm": cadence.rpm, "value": cadence.value(at: time),
                                 "later": cadence.value(at: time + 3.5)]))
    }
    try SimGolden.check("trainer-sensors", [
      Golden.Case("cycling-power", input: "CyclingPower.parse", output: power),
      Golden.Case("csc", input: "CyclingSpeedCadence.parse", output: csc),
      Golden.Case("calibration", input: "CyclingPower.parseCalibration", output: calibration),
      Golden.Case("crank-cadence", input: "CrankCadence", output: trace),
    ])
  }

  @Test func controls() throws {
    var random = Golden.Seeded(state: 0x5F7)
    let modes: [Headwind.Mode?] = [nil, .off, .heartRate, .speed, .manual, .sleep]
    var headwind: [[String: AnyEncodable]] = []
    for percent in [-5, 0, 1, 50, 100, 140] {
      for (m, mode) in modes.enumerated() {
        headwind.append(goldenObject(["percent": percent, "mode": m, "out": Headwind.commands(for: percent, from: mode).map(Self.list)]))
      }
    }
    var states: [[String: AnyEncodable]] = []
    for k in 0..<30 {
      var b = Self.bytes(&random, k % 6)
      if k % 3 != 0, b.count >= 2 { b[0] = 0xFD; b[1] = 0x01 }
      if b.count >= 4, k % 2 == 0 { b[3] = UInt8(k % 7) }
      let s = Headwind.parseState(Data(b))
      states.append(goldenObject(["in": b.map(Int.init), "percent": s?.percent, "mode": s?.mode.map { Int($0.rawValue) }, "parsed": s != nil]))
    }
    let names: [String?] = [nil, "HEADWIND 1A2B", "headwind", "KICKR", "Head"]
    var roadFeel: [[String: AnyEncodable]] = []
    for surface in RoadSurface.allCases {
      for speed in [0, 0.99, 1, 3, 6, 8.5, 12] {
        for strength in [-1, 0, 0.25, 1, 1.5, 3] {
          let feel = RoadFeel.on(surface, speed: speed, strength: strength)
          roadFeel.append(goldenObject(["surface": SimJSON.surface(surface), "speed": speed, "strength": strength,
                                        "outSurface": SimJSON.surface(feel.surface), "intensity": feel.intensity,
                                        "tacx": Self.list(TacxNeoRoadFeel().command(feel))]))
        }
      }
    }
    try SimGolden.check("trainer-controls", [
      Golden.Case("headwind-commands", input: "Headwind.commands", output: headwind),
      Golden.Case("headwind-state", input: "Headwind.parseState", output: states),
      Golden.Case("headwind-names", input: names, output: names.map { Headwind.isHeadwind(named: $0) }),
      Golden.Case("road-feel", input: "RoadFeel.on", output: roadFeel),
    ] + SimShifterGolden.cases(&random))
  }
}
