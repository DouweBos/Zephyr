import Foundation

/// A rider who has signed in on this device: their account and when they last rode here.
public struct Rider: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  public var profile: AccountProfile
  public var lastActive: Date?

  public init(id: String, profile: AccountProfile, lastActive: Date? = nil) {
    self.id = id
    self.profile = profile
    self.lastActive = lastActive
  }

  /// Safe as a folder and defaults-suite name: the account id with anything but letters, digits, `-` and `_` dropped.
  public var storageKey: String {
    let kept = id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
    let key = String(String.UnicodeScalarView(kept))
    return key.isEmpty ? "rider" : key
  }
}

/// The riders sharing one device, in the order they first signed in, and who rides now.
public struct RiderRoster: Codable, Hashable, Sendable {
  public private(set) var riders: [Rider]
  public private(set) var activeRiderID: String?
  /// The rider who chose "Start as me without asking": Zephyr opens as them, without the picker, until changed.
  public private(set) var startsAsID: String?

  public init(riders: [Rider] = [], activeRiderID: String? = nil) {
    self.riders = riders
    self.activeRiderID = activeRiderID
  }

  public var active: Rider? { riders.first { $0.id == activeRiderID } }

  public func rider(_ id: String) -> Rider? { riders.first { $0.id == id } }

  /// Who to start as with no rider asked for: the one who was riding last, else the first.
  public var lastRider: Rider? {
    active ?? riders.max { ($0.lastActive ?? .distantPast) < ($1.lastActive ?? .distantPast) } ?? riders.first
  }

  /// The rider who starts without asking, while they're still on the device.
  public var startsAs: Rider? { startsAsID.flatMap(rider) }

  /// Who opens at launch: the rider named, else the one who starts without asking, else the last to ride.
  public func launchRider(requested: String? = nil) -> Rider? {
    requested.flatMap(rider) ?? startsAs ?? lastRider
  }

  /// "Who's riding?" asks at launch whenever more than one rider is signed in, unless one was named or starts without asking.
  public func asksAtLaunch(requested: String?) -> Bool { requested == nil && startsAs == nil && riders.count > 1 }

  /// "Start as me without asking" for this rider, or nil to ask again.
  public mutating func startWithoutAsking(as id: String?) {
    startsAsID = id.flatMap { rider($0)?.id }
  }

  /// Adds the account as a rider, or refreshes their name and picture; their place in the list stays.
  public mutating func add(_ account: SignedInAccount) {
    if let index = riders.firstIndex(where: { $0.id == account.id }) {
      riders[index].profile = account.profile
    } else {
      riders.append(Rider(id: account.id, profile: account.profile))
    }
  }

  public mutating func activate(_ id: String?, at date: Date = .now) {
    activeRiderID = id
    if let id, let index = riders.firstIndex(where: { $0.id == id }) { riders[index].lastActive = date }
  }

  public mutating func remove(_ id: String) {
    riders.removeAll { $0.id == id }
    if activeRiderID == id { activeRiderID = nil }
    if startsAsID == id { startsAsID = nil }
  }

  /// Every account signed in on the device is a rider; riders whose session has gone stay, to sign in again.
  public mutating func reconcile(with accounts: [SignedInAccount]) {
    for account in accounts { add(account) }
  }
}
