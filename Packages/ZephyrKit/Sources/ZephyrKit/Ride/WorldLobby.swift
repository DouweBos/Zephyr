import Foundation

/// Who rides on Aeolia right now, as `GET /api/world/lobby` answers it (`Lobby` in api/): the same for everyone asking
/// at the same moment, so the apps show it without the ride engine.
nonisolated public struct WorldLobby: Codable, Hashable, Sendable {
  public struct Rider: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    /// Two-letter country code, shown as text.
    public let country: String
    public let wattsPerKg: Double
    /// The world rider kit they wear (`RiderLook.worldKit(_:)`).
    public let kit: Int
    public let routeID: String
    /// Unix seconds they rode out and will stop.
    public let onAt: Int
    public let offAt: Int
    /// The pacer whose group they ride in; nil riding on their own.
    public let leader: Int?

    public init(id: Int, name: String, country: String, wattsPerKg: Double, kit: Int, routeID: String, onAt: Int, offAt: Int,
                leader: Int? = nil) {
      self.id = id
      self.name = name
      self.country = country
      self.wattsPerKg = wattsPerKg
      self.kit = kit
      self.routeID = routeID
      self.onAt = onAt
      self.offAt = offAt
      self.leader = leader
    }
  }

  public struct Pacer: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let routeID: String

    public init(id: Int, name: String, routeID: String) {
      self.id = id
      self.name = name
      self.routeID = routeID
    }
  }

  /// Unix seconds the lobby was drawn at.
  public let at: Int
  /// Everyone riding on Aeolia, the pacers' groups included.
  public let riding: Int
  public let pacers: [Pacer]
  public let riders: [Rider]

  public init(at: Int, riding: Int, pacers: [Pacer], riders: [Rider]) {
    self.at = at
    self.riding = riding
    self.pacers = pacers
    self.riders = riders
  }

  /// How many ride in the pacer's group now, matched by id, or by name when the ladder's ids differ.
  public func groupSize(pacerID: Int, name: String) -> Int {
    let id = pacers.first { $0.id == pacerID }?.id ?? pacers.first { $0.name == name }?.id ?? pacerID
    return riders.count { $0.leader == id }
  }

  /// The riders who rode out most recently, on their own or with friends rather than in a pacer's group.
  public func latest(_ count: Int) -> [Rider] {
    Array(riders.filter { $0.leader == nil }.sorted { ($0.onAt, $0.id) > ($1.onAt, $1.id) }.prefix(count))
  }
}

extension ZephyrAPI {
  /// The lobby decoded, for the apps' own lobby; the ride engine takes `worldLobby()`'s JSON as it is.
  public func lobby() async throws -> WorldLobby {
    try JSONDecoder.zephyr.decode(WorldLobby.self, from: try await worldLobby())
  }
}
