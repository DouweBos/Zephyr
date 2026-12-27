import Foundation

/// A place where roads meet and people live: its character sets the houses and how tightly they stand.
nonisolated public struct Town: Hashable, Sendable {
  public enum Kind: String, Sendable, CaseIterable {
    /// Tall terraces and warehouses round a harbour.
    case harbour
    /// The old town: tall terraces round the square.
    case market
    /// A street of terraces at the crossroads, cottages beyond.
    case village
    /// A few cottages and farms, no terraces.
    case hamlet
  }

  public let junction: String
  public let kind: Kind

  /// Out to here from the junction the houses stand shoulder to shoulder along the street, metres.
  public var coreM: Double {
    switch kind {
    case .harbour: 200
    case .market: 230
    case .village: 130
    case .hamlet: 0
    }
  }

  /// Out to here houses stand here and there along the roads, metres.
  public var spreadM: Double { kind == .hamlet ? 260 : 420 }
}

extension Town {
  /// Aeolia's towns; the col, the beacon and the lighthouse stand alone.
  public static let aeolia: [Town] = [
    Town(junction: "havenmouth", kind: .harbour), Town(junction: "quay", kind: .harbour),
    Town(junction: "north-bay", kind: .harbour), Town(junction: "market", kind: .market),
    Town(junction: "windmill-corner", kind: .village), Town(junction: "polder-cross", kind: .village),
    Town(junction: "north-dyke", kind: .village), Town(junction: "saltpans", kind: .village),
    Town(junction: "vintners-cross", kind: .village), Town(junction: "beech-crossing", kind: .village),
    Town(junction: "east-cross", kind: .hamlet), Town(junction: "ridge-foot", kind: .hamlet),
    Town(junction: "east-bay", kind: .hamlet), Town(junction: "fort-hill", kind: .hamlet),
    Town(junction: "chapel-hill", kind: .hamlet),
  ]
}
