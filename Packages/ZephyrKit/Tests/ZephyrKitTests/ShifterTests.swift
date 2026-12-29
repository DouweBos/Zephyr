import Foundation
import Testing
@testable import ZephyrKit

/// Hardware shifters: buttons bound to ride actions, pressed once per push, and Zwift Click and Play notifications read
/// from the community-documented bytes.
struct ShifterTests {
  @Test func standardBindingsShiftOnTheShouldersAndTheDpad() {
    let bindings = ShifterBindings.standard
    #expect(bindings.action(for: .rightShoulder) == .shiftUp && bindings.action(for: .leftShoulder) == .shiftDown)
    #expect(bindings.action(for: .dpadUp) == .shiftUp && bindings.action(for: .dpadDown) == .shiftDown)
    #expect(bindings.action(for: .b) == .shiftDown && bindings.action(for: .a) == .lap && bindings.action(for: .y) == .skipInterval)
    #expect(bindings.action(for: .x) == .camera && ShifterAction.camera.command == .cycleCamera)
    #expect(bindings.button(for: .shiftUp) == .rightShoulder)
    #expect(ShifterAction.shiftUp.command == .shift(up: true) && ShifterAction.lap.command == .lap)
  }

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

  @Test func aHeldButtonActsOnceWhenItGoesDown() {
    var presses = ButtonPresses()
    #expect(presses.update(held: [.rightShoulder]) == [.rightShoulder])
    #expect(presses.update(held: [.rightShoulder]).isEmpty, "still held")
    #expect(presses.update(held: [.rightShoulder, .a]) == [.a])
    #expect(presses.update(held: []).isEmpty)
    #expect(presses.update(held: [.rightShoulder]) == [.rightShoulder])
  }

  @Test func zwiftClickNotificationsReadPlusAndMinus() {
    // 0x37, field 1 (plus) and field 2 (minus), 0 while pressed.
    #expect(ZwiftController.parse(Data([0x37, 0x08, 0x00, 0x10, 0x01])) == .buttons([.rightShoulder]))
    #expect(ZwiftController.parse(Data([0x37, 0x08, 0x01, 0x10, 0x00])) == .buttons([.leftShoulder]))
    #expect(ZwiftController.parse(Data([0x37, 0x08, 0x01, 0x10, 0x01])) == .buttons([]))
    #expect(ZwiftController.parse(Data([0x15])) == .idle)
    #expect(ZwiftController.parse(Data([0x19, 0x10, 0x5D])) == .other(0x19), "battery")
    #expect(ZwiftController.parse(Data()) == nil)
  }

  @Test func zwiftPlayNotificationsReadEachSidesButtons() {
    // 0x07: field 1 the side (0 right, 1 left), 2–5 the four buttons, 6 on/off, 7 the shifter paddle, 8–9 the joystick.
    let rightShifter = Data([0x07, 0x08, 0x00, 0x10, 0x01, 0x18, 0x01, 0x20, 0x01, 0x28, 0x01, 0x30, 0x01, 0x38, 0x00,
                             0x40, 0x00, 0x48, 0x00])
    #expect(ZwiftController.parse(rightShifter) == .buttons([.rightShoulder]), "the joystick at rest isn't a press")
    let rightB = Data([0x07, 0x08, 0x00, 0x10, 0x01, 0x18, 0x01, 0x20, 0x01, 0x28, 0x00, 0x30, 0x01, 0x38, 0x01])
    #expect(ZwiftController.parse(rightB) == .buttons([.b]))
    let leftShifterAndDown = Data([0x07, 0x08, 0x01, 0x10, 0x01, 0x18, 0x01, 0x20, 0x01, 0x28, 0x00, 0x30, 0x01, 0x38, 0x00])
    #expect(ZwiftController.parse(leftShifterAndDown) == .buttons([.leftShoulder, .dpadDown]))
    // A joystick past 70% spills into a second varint byte without upsetting the fields after it.
    #expect(ZwiftController.varints(Data([0x40, 0xC8, 0x01, 0x48, 0x05])) == [8: 200, 9: 5])
  }

  @Test func zwiftControllersAreKnownByTheirManufacturerData() {
    #expect(ZwiftController.kind(manufacturerData: Data([0x4A, 0x09, 0x09, 0x12, 0x34])) == .click)
    #expect(ZwiftController.kind(manufacturerData: Data([0x4A, 0x09, 0x02, 0x12, 0x34])) == .playRight)
    #expect(ZwiftController.kind(manufacturerData: Data([0x4A, 0x09, 0x03])) == .playLeft)
    #expect(ZwiftController.kind(manufacturerData: Data([0x4C, 0x00, 0x09])) == nil)
    #expect(ZwiftController.handshake == Data([0x52, 0x69, 0x64, 0x65, 0x4F, 0x6E]))
    #expect(ZwiftController.isHandshakeReply(Data([0x52, 0x69, 0x64, 0x65, 0x4F, 0x6E, 0x01, 0x03])))
  }
}
