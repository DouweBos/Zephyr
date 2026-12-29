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

  /// "Who's riding?" asks at launch whenever more than one rider is signed in, unless one was named.
  public func asksAtLaunch(requested: String?) -> Bool { requested == nil && riders.count > 1 }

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
  }

  /// Every account signed in on the device is a rider; riders whose session has gone stay, to sign in again.
  public mutating func reconcile(with accounts: [SignedInAccount]) {
    for account in accounts { add(account) }
  }
}
