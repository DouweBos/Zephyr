import Foundation

/// How hard the trainer should shake the bike for the road under the rider: a surface and a strength, 0–100%.
nonisolated public struct RoadFeel: Hashable, Sendable {
  public let surface: RoadSurface
  public let intensity: Int

  public init(surface: RoadSurface, intensity: Int) {
    self.surface = surface
    self.intensity = min(100, max(0, intensity))
  }

  public static let off = RoadFeel(surface: .asphalt, intensity: 0)
  public var isOff: Bool { surface == .asphalt || intensity == 0 }

  /// Strength at full speed by surface, held well under the trainer's maximum (spec/engine/ride-simulation.md).
  public static func peak(_ surface: RoadSurface) -> Double {
    switch surface {
    case .asphalt: 0
    case .worn: 15
    case .bricks: 20
    case .boardwalk: 25
    case .gravel: 25
    case .cobbles: 55
    }
  }

  /// Speed at and above which a surface shakes at its peak (30 km/h); below it the shaking falls with speed.
  public static let fullSpeed = 8.5
  /// The share of the peak still felt just above walking pace.
  public static let floor = 0.2

  /// The rider's strength setting: a share of the peaks, 25–150% in 25% steps.
  public static let strengths: [Double] = [0.25, 0.5, 0.75, 1, 1.25, 1.5]

  /// The feel for a surface at a speed (m/s) and the rider's strength, in 5% steps so the trainer only hears about real
  /// changes; off when stopped.
  public static func on(_ surface: RoadSurface, speed: Double, strength: Double = 1) -> RoadFeel {
    let strength = min(strengths.last ?? 1, max(0, strength))
    guard speed >= 1, peak(surface) > 0, strength > 0 else { return .off }
    let scale = floor + (1 - floor) * min(1, speed / fullSpeed)
    return RoadFeel(surface: surface, intensity: Int((peak(surface) * scale * strength / 5).rounded()) * 5)
  }
}

/// A trainer's own way of shaking the bike for the road: the service it's offered on, where to write, and the bytes.
public protocol RoadFeelProtocol: Sendable {
  var service: String { get }
  var writeCharacteristic: String { get }
  func command(_ feel: RoadFeel) -> Data
}

/// Tacx NEO road feel: ANT+ FE-C data page 0xFC ("NeoTraining") tunnelled over Tacx's FE-C over BLE service, as
/// Tacx's own app sends it (acknowledged message 0x4F, channel 5, XOR checksum over every byte before it).
nonisolated public struct TacxNeoRoadFeel: RoadFeelProtocol {
  public let service = "6E40FEC1-B5A3-F393-E0A9-E50E24DCCA9E"
  public let writeCharacteristic = "6E40FEC3-B5A3-F393-E0A9-E50E24DCCA9E"
  public let notifyCharacteristic = "6E40FEC2-B5A3-F393-E0A9-E50E24DCCA9E"

  /// The NEO's road-surface types (page 0xFC byte 5).
  public enum Surface: UInt8, Sendable {
    case off = 0, concretePlates, cattleGrid, cobblestonesHard, cobblestonesSoft, brickRoad, offRoad, gravel, ice, woodenBoards
  }

  public init() {}

  /// Zephyr's surfaces as the NEO's closest ones.
  public static func surface(for surface: RoadSurface) -> Surface {
    switch surface {
    case .asphalt: .off
    case .worn: .offRoad
    case .cobbles: .cobblestonesHard
    case .gravel: .gravel
    case .bricks: .brickRoad
    case .boardwalk: .woodenBoards
    }
  }

  public func command(_ feel: RoadFeel) -> Data {
    let surface = feel.isOff ? Surface.off : Self.surface(for: feel.surface)
    // Power correction 0, training type 0 (not isokinetic), no setpoint, reserved, surface, intensity, reserved.
    return Self.message([0xFC, 0x00, 0x00, 0x00, 0x00, surface.rawValue, UInt8(feel.isOff ? 0 : feel.intensity), 0x00])
  }

  /// An ANT message around an 8-byte data page: sync, length 9, acknowledged data, channel, page, checksum.
  public static func message(_ page: [UInt8], channel: UInt8 = 5, acknowledged: Bool = true) -> Data {
    precondition(page.count == 8)
    var bytes: [UInt8] = [0xA4, 0x09, acknowledged ? 0x4F : 0x4E, channel] + page
    bytes.append(bytes.reduce(0, ^))
    return Data(bytes)
  }
}
