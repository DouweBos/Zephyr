import Foundation
import Testing
@testable import ZephyrKit

struct RoadFeelTests {
  @Test func roadFeelScalesWithSurfaceAndSpeed() {
    #expect(RoadFeel.on(.cobbles, speed: 0.5) == .off)
    #expect(RoadFeel.on(.asphalt, speed: 10).isOff)
    let slow = RoadFeel.on(.cobbles, speed: 2), fast = RoadFeel.on(.cobbles, speed: 12)
    #expect(slow.intensity < fast.intensity)
    #expect(fast.intensity == 55)
    #expect(RoadFeel.on(.gravel, speed: 12).intensity < fast.intensity)
    #expect(RoadFeel.on(.worn, speed: 12).intensity < RoadFeel.on(.bricks, speed: 12).intensity)
    #expect(RoadSurface.allCases.allSatisfy { RoadFeel.on($0, speed: 20).intensity % 5 == 0 && RoadFeel.on($0, speed: 20).intensity <= 60 })
  }

  @Test func theRidersStrengthScalesTheFeelAndOffSendsNone() {
    #expect(RoadFeel.on(.cobbles, speed: 12, strength: 0.5).intensity == 30)
    #expect(RoadFeel.on(.cobbles, speed: 12, strength: 1.5).intensity == 85)
    #expect(RoadFeel.on(.cobbles, speed: 12, strength: 9).intensity == 85, "held at the largest strength")
    #expect(RoadFeel.on(.gravel, speed: 12, strength: 1.5).intensity % 5 == 0)
    #expect(RoadFeel.on(.cobbles, speed: 12, strength: 0) == .off)
    #expect(TrainerFeel().roadFeel(on: .cobbles, speed: 12) == RoadFeel.on(.cobbles, speed: 12))
    #expect(TrainerFeel(roadFeel: false).roadFeel(on: .cobbles, speed: 12) == .off)
    #expect(TrainerFeel(roadFeelStrength: 0.25).roadFeel(on: .cobbles, speed: 12).intensity == 15)
  }

  @Test func tacxRoadFeelEncodesPageFC() {
    let neo = TacxNeoRoadFeel()
    // Hard cobblestones at 50%: A4 09 4F 05 | FC 00 00 00 00 03 32 00 | XOR of the twelve bytes before it.
    #expect([UInt8](neo.command(RoadFeel(surface: .cobbles, intensity: 50)))
            == [0xA4, 0x09, 0x4F, 0x05, 0xFC, 0x00, 0x00, 0x00, 0x00, 0x03, 0x32, 0x00, 0x2A])
    // A frame Tacx's own app sends (isokinetic at 88 × 0.05 m/s), checksum as captured.
    #expect([UInt8](TacxNeoRoadFeel.message([0xFC, 0x00, 0x01, 0x58, 0x00, 0x00, 0x00, 0x00])).last == 0x42)
    // A page 16 broadcast the trainer sends, checksum as captured.
    #expect([UInt8](TacxNeoRoadFeel.message([0x10, 0x19, 0xDC, 0x7E, 0x00, 0x00, 0xFF, 0x24], acknowledged: false)).last == 0x96)
    let off = [UInt8](neo.command(.off))
    #expect(off[9] == 0 && off[10] == 0)
    #expect(TacxNeoRoadFeel.surface(for: .gravel) == .gravel)
    #expect(TacxNeoRoadFeel.surface(for: .boardwalk) == .woodenBoards)
    #expect(TacxNeoRoadFeel.surface(for: .bricks) == .brickRoad)
    #expect(neo.service == "6E40FEC1-B5A3-F393-E0A9-E50E24DCCA9E")
    #expect(neo.writeCharacteristic == "6E40FEC3-B5A3-F393-E0A9-E50E24DCCA9E")
  }
}
