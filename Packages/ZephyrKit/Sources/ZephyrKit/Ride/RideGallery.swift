import Foundation

/// A moment of a ride worth a still in its gallery (spec/composites/ride-gallery.md).
nonisolated public struct RideMoment: Codable, Hashable, Sendable {
  public enum Kind: String, Codable, CaseIterable, Sendable {
    case summit, sprint, finish, levelUp, badge, scenic, manual

    /// Moments the ride earned, which a still of the scenery gives way to when the gallery is full.
    public var isMilestone: Bool { ![.scenic, .manual].contains(self) }

    public var symbol: String {
      switch self {
      case .summit: "mountain.2.fill"
      case .sprint: "bolt.fill"
      case .finish: "flag.checkered"
      case .levelUp: "star.fill"
      case .badge: "rosette"
      case .scenic: "photo"
      case .manual: "camera.fill"
      }
    }
  }

  public var kind: Kind
  public var caption: String
  /// Ride seconds and metres along the road when it happened.
  public var second: Int
  public var distance: Double
  /// What a scenic still frames behind the rider: a landmark's place on the island.
  public var focusX: Double?
  public var focusY: Double?

  public init(kind: Kind, caption: String, second: Int, distance: Double, focusX: Double? = nil, focusY: Double? = nil) {
    self.kind = kind
    self.caption = caption
    self.second = second
    self.distance = distance
    self.focusX = focusX
    self.focusY = focusY
  }
}
