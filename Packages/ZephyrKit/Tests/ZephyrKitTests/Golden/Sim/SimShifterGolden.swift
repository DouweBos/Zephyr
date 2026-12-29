import Foundation
import Testing
@testable import ZephyrKit

/// Shifter bindings, button edges and Zwift controller messages for `SimTrainerGoldenTests`.
enum SimShifterGolden {
  static func key(_ key: ShifterKey) -> [String: AnyEncodable] {
    switch key {
    case .key(let usage): goldenObject(["key": usage])
    case .media(let media): goldenObject(["media": media.rawValue])
    }
  }

  static func buttons(_ set: Set<ControllerButton>) -> [String] { ControllerButton.allCases.filter(set.contains).map(\.rawValue) }

  static func bindings(_ b: ShifterBindings) -> [String: AnyEncodable] {
    goldenObject([
      "buttons": ControllerButton.allCases.map { b.action(for: $0)?.rawValue },
      "first": ShifterAction.allCases.map { b.button(for: $0)?.rawValue },
      "keys": ShifterAction.allCases.map { b.key(for: $0).map(key) },
    ])
  }

  static func cases(_ random: inout Golden.Seeded) -> [Golden.Case] {
    let keys: [ShifterKey] = [.key(0x52), .key(0x51), .key(0x04), .key(0x80), .media(.volumeUp), .media(.next), .key(0x2C)]
    var b = ShifterBindings.standard
    var ops: [[String: AnyEncodable]] = [goldenObject(["op": "standard", "state": bindings(b)])]
    for _ in 0..<60 {
      let action = random.pick(ShifterAction.allCases)
      if random.chance(0.5) {
        let button: ControllerButton? = random.chance(0.15) ? nil : random.pick(ControllerButton.allCases)
        b.bind(action, to: button)
        ops.append(goldenObject(["op": "button", "action": action.rawValue, "button": button?.rawValue, "state": bindings(b)]))
      } else {
        let k: ShifterKey? = random.chance(0.15) ? nil : random.pick(keys)
        b.bind(action, toKey: k)
        ops.append(goldenObject(["op": "key", "action": action.rawValue, "keyValue": k.map(key), "state": bindings(b),
                                 "lookups": keys.map { b.action(for: $0)?.rawValue }]))
      }
    }
    var presses = ButtonPresses()
    var edges: [[String: AnyEncodable]] = []
    for _ in 0..<40 {
      let held = Set(ControllerButton.allCases.filter { _ in random.chance(0.25) })
      edges.append(goldenObject(["held": buttons(held), "pressed": presses.update(held: held).map(\.rawValue)]))
    }
    let titles = (0..<0x90).map { ShifterKey.keyTitle($0) }
    let mediaTitles = ShifterKey.MediaKey.allCases.map { ShifterKey.media($0).title }
    var zwift: [[String: AnyEncodable]] = []
    let fixed: [[UInt8]] = [[0x37, 0x08, 0x00, 0x10, 0x01], [0x37, 0x08, 0x01, 0x10, 0x00], [0x37], [0x15, 0x08, 0x00],
                            [0x07, 0x08, 0x01, 0x10, 0x00, 0x18, 0x01, 0x20, 0x00, 0x28, 0x01, 0x38, 0x00],
                            [0x07, 0x08, 0x00, 0x10, 0x00, 0x18, 0x00, 0x20, 0x01, 0x28, 0x00, 0x38, 0x01],
                            [0x07, 0x08, 0x00, 0x12, 0x00, 0x10, 0x00], [0x07, 0x08, 0x80, 0x01, 0x10, 0x00], [0x19, 0x00], []]
    var messages = fixed
    for k in 0..<40 {
      let type: UInt8 = [0x37, 0x07, 0x15, 0x23][k % 4]
      messages.append([type] + (0..<random.int(0...14)).map { _ in UInt8(random.chance(0.6) ? random.int(0...8) * 8 : random.int(0...255)) })
    }
    for m in messages {
      let out: AnyEncodable = switch ZwiftController.parse(Data(m)) {
      case nil: AnyEncodable(Optional<String>.none)
      case .buttons(let set): AnyEncodable(goldenObject(["buttons": buttons(set)]))
      case .idle: AnyEncodable("idle")
      case .other(let type): AnyEncodable(goldenObject(["other": Int(type)]))
      }
      zwift.append(goldenObject(["in": m.map(Int.init), "out": out]))
    }
    let manufacturer: [[UInt8]] = [[0x4A, 0x09, 2], [0x4A, 0x09, 3], [0x4A, 0x09, 9], [0x4A, 0x09, 4], [0x09, 0x4A, 2], [0x4A, 0x09]]
    let waves: [[UInt8]] = [ZwiftController.shiftWave, [], Array(0..<20), [127]]
    let sides: [ZwiftController.Side] = [.left, .right, .both]
    return [
      Golden.Case("shifter-bindings", input: "ShifterBindings", output: ops),
      Golden.Case("button-presses", input: "ButtonPresses", output: edges),
      Golden.Case("key-titles", input: mediaTitles, output: titles),
      Golden.Case("zwift-parse", input: "ZwiftController.parse", output: zwift),
      Golden.Case("zwift-kind", input: manufacturer.map { $0.map(Int.init) }, output: manufacturer.map { data -> String? in
        ZwiftController.kind(manufacturerData: Data(data)).map { "\($0)" }
      }),
      Golden.Case("zwift-vibrate", input: waves.map { $0.map(Int.init) }, output: waves.flatMap { wave in
        sides.map { ZwiftController.vibrate(wave: wave, side: $0).map(Int.init) }
      }),
      Golden.Case("zwift-handshake", input: ["RideOn", "RideOnX", "Ride"], output: ["RideOn", "RideOnX", "Ride"].map {
        ZwiftController.isHandshakeReply(Data($0.utf8))
      }),
    ]
  }
}
