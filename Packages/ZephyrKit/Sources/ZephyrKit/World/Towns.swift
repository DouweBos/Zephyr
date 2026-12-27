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
  /// A stretch of road lined with a terrace: a share of the way along it, on the left, the right or both sides (-1, 1, 0).
  public struct Street: Hashable, Sendable, Decodable {
    public let road: String
    public let from: Double, to: Double
    public let side: Int
    public let kind: Kind

    public init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      road = try c.decode(String.self, forKey: .road)
      from = try c.decode(Double.self, forKey: .from)
      to = try c.decode(Double.self, forKey: .to)
      side = try c.decode(Int.self, forKey: .side)
      let name = try c.decode(String.self, forKey: .kind)
      guard let kind = Kind(rawValue: name) else {
        throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "no town kind \(name)")
      }
      self.kind = kind
    }

    enum CodingKeys: String, CodingKey { case road, from, to, side, kind }
  }

  /// Aeolia's terraced streets beyond the cores, as its design lays them out.
  public static let aeoliaStreets: [Street] = AeoliaDesign.aeolia.streets

  /// Aeolia's towns, as its design names them; the col, the beacon and the lighthouse stand alone.
  public static let aeolia: [Town] = AeoliaDesign.aeolia.towns.compactMap { row in
    Kind(rawValue: row[1]).map { Town(junction: row[0], kind: $0) }
  }
}
