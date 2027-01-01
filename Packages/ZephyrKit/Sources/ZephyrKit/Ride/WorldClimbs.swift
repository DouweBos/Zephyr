import Foundation

/// A classic climb behind one of Summit Isle's gates, as `GET /api/world/climbs` lists it (`WorldClimb` in api/).
nonisolated public struct WorldClimb: Codable, Hashable, Sendable, Identifiable {
  public let segmentID: String
  public let routeID: String
  public let name: String
  /// Where it starts: "from Bédoin".
  public let side: String
  public let country: String
  public let lengthKm: Double
  public let gainM: Double
  public let averagePct: Double
  public let maxPct: Double

  public var id: String { segmentID }

  public init(segmentID: String, routeID: String, name: String, side: String, country: String, lengthKm: Double, gainM: Double,
              averagePct: Double, maxPct: Double) {
    self.segmentID = segmentID
    self.routeID = routeID
    self.name = name
    self.side = side
    self.country = country
    self.lengthKm = lengthKm
    self.gainM = gainM
    self.averagePct = averagePct
    self.maxPct = maxPct
  }
}

/// Summit Isle's gates in their order round the plaza, the same for everyone; a new climb ships as data.
nonisolated public struct WorldClimbs: Codable, Hashable, Sendable {
  public let climbs: [WorldClimb]

  public init(climbs: [WorldClimb]) { self.climbs = climbs }
}

extension ZephyrAPI {
  /// The hub's climbs, public.
  public func worldClimbs() async throws -> WorldClimbs {
    try await get("api/world/climbs", authenticated: false)
  }
}
