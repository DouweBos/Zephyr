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
  /// Aeolia's towns, as its design names them; the col, the beacon and the lighthouse stand alone.
  public static let aeolia: [Town] = AeoliaDesign.aeolia.towns.compactMap { row in
    Kind(rawValue: row[1]).map { Town(junction: row[0], kind: $0) }
  }
}
