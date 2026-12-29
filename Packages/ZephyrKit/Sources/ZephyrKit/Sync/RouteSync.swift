import Foundation

/// A device's imported routes as route sync sees them: each island's file and when it last changed, and when
/// routes were deleted here.
@MainActor
public protocol RouteSyncStore: AnyObject {
  /// Milliseconds since 1970 by route id, for the routes on this device.
  var routeStamps: [String: Double] { get }
  /// Milliseconds since 1970 by route id, for routes deleted on this device.
  var routeTombstones: [String: Double] { get }
  func routeFile(id: String) -> Data?
  /// Takes in an island from the account, stamped with its time there.
  func takeRoute(_ json: Data, stamp: Double) async
  /// Takes away a route deleted on another device.
  func dropRoute(id: String, stamp: Double)
}

/// Keeps the rider's imported routes the same on each of their Macs through the Worker: island files go up and come
/// down whole, last write wins by each route's time, and a deletion leaves a tombstone so every Mac drops it.
public enum RouteSync {
  /// A route in the account, deleted ones as tombstones.
  public struct Entry: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var updatedAt: Double
    public var deleted: Bool

    public init(id: String, name: String, updatedAt: Double, deleted: Bool) {
      self.id = id
      self.name = name
      self.updatedAt = updatedAt
      self.deleted = deleted
    }
  }

  public struct Plan: Equatable, Sendable {
    public var upload: [String] = []
    public var download: [String] = []
    public var drop: [String] = []
    public var deleteRemote: [String] = []
  }

  /// What one sync does, the newer side winning for each route.
  public static func plan(local: [String: Double], tombstones: [String: Double], remote: [Entry]) -> Plan {
    var plan = Plan()
    let remoteByID = Dictionary(remote.map { ($0.id, $0) }) { a, b in a.updatedAt >= b.updatedAt ? a : b }
    for (id, stamp) in local.sorted(by: { $0.key < $1.key }) {
      guard let entry = remoteByID[id] else {
        plan.upload.append(id)
        continue
      }
      if stamp > entry.updatedAt {
        plan.upload.append(id)
      } else if stamp < entry.updatedAt {
        if entry.deleted { plan.drop.append(id) } else { plan.download.append(id) }
      }
    }
    for entry in remoteByID.values.sorted(by: { $0.updatedAt < $1.updatedAt }) where local[entry.id] == nil && !entry.deleted {
      if let deleted = tombstones[entry.id], deleted >= entry.updatedAt {
        plan.deleteRemote.append(entry.id)
      } else {
        plan.download.append(entry.id)
      }
    }
    return plan
  }

  /// One pass: the account's list, then the uploads, deletions and downloads it calls for.
  @discardableResult
  public static func sync(_ store: RouteSyncStore, api: ZephyrAPI) async throws -> Plan {
    let remote = try await api.importedRoutes()
    let plan = plan(local: store.routeStamps, tombstones: store.routeTombstones, remote: remote)
    for id in plan.upload {
      guard let file = store.routeFile(id: id), let stamp = store.routeStamps[id] else { continue }
      try await api.putRoute(id: id, json: file, updatedAt: stamp)
    }
    for id in plan.deleteRemote {
      guard let stamp = store.routeTombstones[id] else { continue }
      try await api.deleteRoute(id: id, updatedAt: stamp)
    }
    let stamps = Dictionary(remote.map { ($0.id, $0.updatedAt) }) { max($0, $1) }
    for id in plan.drop { store.dropRoute(id: id, stamp: stamps[id] ?? 0) }
    for id in plan.download {
      await store.takeRoute(try await api.routeFile(id: id), stamp: stamps[id] ?? 0)
    }
    return plan
  }
}
