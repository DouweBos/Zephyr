import Foundation

/// The app's local data as sync sees it: what changed since a time, and how to take in remote changes.
@MainActor
public protocol SyncStore: AnyObject {
  func records(changedSince: Date) -> [SyncRecord]
  /// Applies remote records last-write-wins: a record older than the local copy is ignored.
  func apply(_ records: [SyncRecord])
  /// The plan this device holds before its first sync, so a different one in the account is asked about, not merged.
  var planOnThisDevice: TrainingPlan? { get }
  /// The rider's answer: this device's plan (and settings) win the next sync, or the account's replace them.
  func keepPlan(fromThisDevice: Bool)
}

public extension SyncStore {
  var planOnThisDevice: TrainingPlan? { nil }
  func keepPlan(fromThisDevice: Bool) {}
}

/// Offline-first sync: everything works locally; when signed in, local changes go up and remote ones come down.
@MainActor
public final class SyncEngine {
  public private(set) var lastPushed: Date
  /// The server's `now` from the last pull, in its milliseconds.
  public private(set) var cursor: Double
  private let api: ZephyrAPI
  /// Nil keeps the cursors in memory only, for the mock and tests.
  private let defaults: UserDefaults?
  private let key: String

  public init(api: ZephyrAPI, defaults: UserDefaults? = .standard, key: String = "ZephyrSync") {
    self.api = api
    self.defaults = defaults
    self.key = key
    lastPushed = Date(timeIntervalSince1970: defaults?.double(forKey: "\(key).pushed") ?? 0)
    cursor = defaults?.double(forKey: "\(key).cursor") ?? 0
  }

  public struct Result: Equatable, Sendable {
    public var pushed: Int
    public var pulled: Int
  }

  public func sync(_ store: SyncStore, now: Date = .now) async throws -> Result {
    let outgoing = store.records(changedSince: lastPushed)
    let pushed = outgoing.isEmpty ? 0 : try await api.push(outgoing)
    lastPushed = now
    // The server rewinds `now` a little, so a repeat is possible; last-write-wins makes it harmless.
    let (incoming, serverNow) = try await api.pull(since: cursor)
    store.apply(incoming)
    cursor = serverNow
    defaults?.set(lastPushed.timeIntervalSince1970, forKey: "\(key).pushed")
    defaults?.set(cursor, forKey: "\(key).cursor")
    return Result(pushed: pushed, pulled: incoming.count)
  }

  /// Whether this device has pulled from the account yet.
  public var hasSynced: Bool { cursor > 0 }

  /// Everything in the account, without moving the cursor: to look before the first sync.
  public func remoteRecords() async throws -> [SyncRecord] {
    try await api.pull(since: 0).records
  }

  public func reset() {
    lastPushed = .distantPast
    cursor = 0
    defaults?.removeObject(forKey: "\(key).pushed")
    defaults?.removeObject(forKey: "\(key).cursor")
  }
}
