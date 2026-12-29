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

/// Which moments get a still: every milestone and the rider's own shots while there's room, a few of the scenery spread
/// along the way, never more than `maxStills` a ride.
nonisolated public struct RideGalleryPlanner: Hashable, Sendable {
  public enum Decision: Equatable, Sendable {
    case take
    /// Take it in place of the still at this index of `taken`, which goes.
    case replace(Int)
    case skip
  }

  /// At most this many stills a ride, so a long ride's gallery stays a few megabytes.
  public static let maxStills = 8
  public static let maxScenic = 3
  /// Scenery waits this long after any still and this far after the last scenic one.
  public static let scenicGapS = 45
  public static let scenicGapM = 2000.0
  /// The same moment (a segment's line on a later lap aside) isn't taken twice within this many seconds.
  public static let repeatS = 60
  /// The rider's own shots, at most one this often.
  public static let manualGapS = 2

  public private(set) var taken: [RideMoment] = []

  public init(taken: [RideMoment] = []) {
    self.taken = taken
  }

  public func decide(_ moment: RideMoment) -> Decision {
    if taken.contains(where: { $0.kind == moment.kind && $0.caption == moment.caption && moment.second - $0.second < Self.repeatS }) {
      return .skip
    }
    switch moment.kind {
    case .scenic:
      let scenic = taken.filter { $0.kind == .scenic }
      guard scenic.count < Self.maxScenic, taken.count < Self.maxStills else { return .skip }
      if let last = taken.last, moment.second - last.second < Self.scenicGapS { return .skip }
      if let last = scenic.last, moment.distance - last.distance < Self.scenicGapM { return .skip }
      return .take
    case .manual:
      if let last = taken.last(where: { $0.kind == .manual }), moment.second - last.second < Self.manualGapS { return .skip }
      return room(giving: [.scenic])
    default:
      return room(giving: [.scenic, .manual])
    }
  }

  /// Takes the moment if it may be taken; the decision says what happened.
  @discardableResult
  public mutating func consider(_ moment: RideMoment) -> Decision {
    let decision = decide(moment)
    switch decision {
    case .take: taken.append(moment)
    case let .replace(index):
      taken.remove(at: index)
      taken.append(moment)
    case .skip: break
    }
    return decision
  }

  /// A place while there's one, else the oldest still of these kinds.
  private func room(giving kinds: [RideMoment.Kind]) -> Decision {
    guard taken.count >= Self.maxStills else { return .take }
    for kind in kinds {
      if let index = taken.firstIndex(where: { $0.kind == kind }) { return .replace(index) }
    }
    return .skip
  }

  /// Landmarks a scenic still frames: the mills, the lighthouse, the belfry, the chapels, the beacon, the fort, the refuge,
  /// the market hall and the harbour's boats.
  public static let scenicKinds: Set<Landmark.Kind> = [.windmill, .lighthouse, .belfry, .chapel, .beacon, .fort, .refuge, .marketHall, .boat]
  /// A landmark this close to the rider and not yet behind them is in the picture.
  public static let scenicRangeM = 110.0

  /// The landmark worth a still from here, riding along `heading` (radians counter-clockwise from east): the nearest
  /// scenic one within range, ahead or beside the rider.
  public static func scenicLandmark(x: Double, y: Double, heading: Double, among landmarks: [Landmark]) -> Landmark? {
    let along = (x: cos(heading), y: sin(heading))
    return landmarks
      .filter { scenicKinds.contains($0.kind) }
      .map { ($0, hypot($0.x - x, $0.y - y)) }
      .filter { mark, metres in
        metres < scenicRangeM && ((mark.x - x) * along.x + (mark.y - y) * along.y) > -metres * 0.2
      }
      .min { $0.1 < $1.1 }?.0
  }
}
