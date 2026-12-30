import Foundation
import Testing
@testable import ZephyrKit

/// Hardware shifters: buttons bound to ride actions, pressed once per push, and Zwift Click and Play notifications read
/// from the community-documented bytes.
struct ShifterTests {

  @Test func bindingAnActionMovesItToOneButton() throws {
    var bindings = ShifterBindings.standard
    bindings.bind(.shiftUp, to: .x)
    #expect(bindings.action(for: .x) == .shiftUp && bindings.button(for: .camera) == nil)
    #expect(bindings.action(for: .rightShoulder) == nil && bindings.action(for: .dpadUp) == nil, "its other buttons let go")
    bindings.bind(.lap, to: .x)
    #expect(bindings.action(for: .x) == .lap && bindings.button(for: .shiftUp) == nil, "a button does one thing")
    bindings.bind(.lap, to: nil)
    #expect(bindings.button(for: .lap) == nil)
    let decoded = try JSONDecoder().decode(ShifterBindings.self, from: JSONEncoder().encode(bindings))
    #expect(decoded == bindings)
  }

  @Test func aKeyBindsBesideTheButtonsAndIsKept() throws {
    var bindings = ShifterBindings.standard
    #expect(bindings.keys.isEmpty, "no key does anything until bound")
    bindings.bind(.shiftUp, toKey: .media(.volumeUp))
    bindings.bind(.shiftDown, toKey: .key(0x51))
    #expect(bindings.action(for: .media(.volumeUp)) == .shiftUp)
    #expect(bindings.action(for: ControllerButton.rightShoulder) == .shiftUp, "the buttons still shift")
    bindings.bind(.shiftUp, toKey: .key(0x52))
    #expect(bindings.action(for: .media(.volumeUp)) == nil && bindings.key(for: .shiftUp) == .key(0x52), "one key per action")
    bindings.bind(.lap, toKey: .key(0x52))
    #expect(bindings.action(for: .key(0x52)) == .lap && bindings.key(for: .shiftUp) == nil, "a key does one thing")
    let decoded = try JSONDecoder().decode(ShifterBindings.self, from: JSONEncoder().encode(bindings))
    #expect(decoded == bindings)
    // Bindings saved before keys existed still read.
    let old = try JSONEncoder().encode(["actions": ShifterBindings.standard.actions])
    #expect(try JSONDecoder().decode(ShifterBindings.self, from: old) == .standard)
    #expect(ShifterKey.media(.volumeUp).title == "Volume up" && ShifterKey.key(0x04).title == "A" && ShifterKey.key(0x1E).title == "1")
    #expect(ShifterKey.key(0x4E).title == "Page down" && ShifterKey.key(0x99).title == "Key 153")
  }
}
