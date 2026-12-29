import Foundation

/// The camera Zephyr World shows a ride through (spec/composites/zephyr-ride.md, Cameras). C steps through them in this
/// order; the number keys 1–6 pick one.
nonisolated public enum RideCamera: String, Codable, CaseIterable, Hashable, Sendable {
  case chase, firstPerson, roadside, drone, high, side

  public var title: String {
    switch self {
    case .chase: "Chase"
    case .firstPerson: "Rider's eye"
    case .roadside: "Roadside"
    case .drone: "Drone"
    case .high: "High"
    case .side: "Side"
    }
  }

  public var symbol: String {
    switch self {
    case .chase: "video"
    case .firstPerson: "eye"
    case .roadside: "camera"
    case .drone: "airplane"
    case .high: "mountain.2"
    case .side: "arrow.left.and.right"
    }
  }

  /// The number key that picks it.
  public var key: Character { Character(String((Self.allCases.firstIndex(of: self) ?? 0) + 1)) }

  public init?(key: Character) {
    guard let n = key.wholeNumberValue, (1...Self.allCases.count).contains(n) else { return nil }
    self = Self.allCases[n - 1]
  }

  /// The camera C changes to.
  public var next: RideCamera {
    let all = Self.allCases
    return all[(all.firstIndex(of: self)! + 1) % all.count]
  }

  /// The name `-ZephyrRideScript`'s `camera` verb takes: `first` for the rider's eye, the rest by their own name.
  public init?(scriptName: String) {
    if scriptName == "first" { self = .firstPerson } else if let camera = RideCamera(rawValue: scriptName) { self = camera } else { return nil }
  }
}
