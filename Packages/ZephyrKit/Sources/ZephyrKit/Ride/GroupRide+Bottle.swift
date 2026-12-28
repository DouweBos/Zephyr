import Foundation

/// Dropped from a group ride: how far back the group's last rider is, and whether the sticky bottle is ready, cooling
/// down or towing you now.
nonisolated public struct CatchUpStatus: Hashable, Sendable, Codable {
  public let metresToGroup: Double
  /// Seconds until the bottle can be taken again; 0 when it's ready.
  public let readyInSeconds: Int
  public let isTowing: Bool

  public init(metresToGroup: Double, readyInSeconds: Int, isTowing: Bool) {
    self.metresToGroup = metresToGroup
    self.readyInSeconds = readyInSeconds
    self.isTowing = isTowing
  }

  public var isReady: Bool { readyInSeconds == 0 && !isTowing }
}

nonisolated extension GroupRide {
  /// The sticky bottle, a game assist for group rides only: more than `bottleFromM` behind the group's last rider you
  /// can take it, and for up to `towS` you ride at that rider's speed plus up to `towCloseMax` until you're on their
  /// wheel; then it's `bottleCooldownS` before the next (convention: JOIN Ride's sticky bottle; unreviewed for the values).
  /// It moves you, never your power: the trainer, ERG and the ride's load never hear it.
  public static let bottleFromM = 20.0
  public static let towS = 20.0
  public static let towCloseMax = 3.0
  public static let towDoneM = 3.0
  public static let bottleCooldownS = 180.0

  /// The group's last rider still with its leader and ahead of you: who a dropped rider chases.
  var groupTail: GroupRider? {
    guard let leader = pacePartner else { return nil }
    return riders.filter {
      ($0.role == .group || $0.isPacePartner) && $0.isOnRoad && !$0.sitsUp && !$0.isAway
        && leader.distance - $0.distance < Self.contactM && $0.distance > you.distance
    }.min { $0.distance < $1.distance }
  }

  /// Whether the bottle is part of this ride: a group ride under way you haven't left or finished.
  var offersBottle: Bool {
    guard let run, run.kind == .groupRide, run.leftAt == nil, run.finishTimes[0] == nil else { return false }
    return true
  }

  /// "Too far behind" and the bottle, while you're off the back of a group ride or on the bottle.
  public var catchUpStatus: CatchUpStatus? {
    guard offersBottle, let run, let tail = groupTail else { return nil }
    let gap = tail.distance - you.distance
    let towing = run.towUntil.map { time < $0 } ?? false
    guard towing || gap > Self.bottleFromM else { return nil }
    return CatchUpStatus(metresToGroup: gap, readyInSeconds: Int(max(0, run.bottleReadyAt - time).rounded(.up)), isTowing: towing)
  }

  /// Takes the sticky bottle when it's offered and ready; returns whether it was taken.
  @discardableResult
  public mutating func takeBottle() -> Bool {
    guard catchUpStatus?.isReady == true else { return false }
    run?.towUntil = time + Self.towS
    run?.bottleReadyAt = time + Self.bottleCooldownS
    run?.bottles += 1
    return true
  }

  /// Once a second: the tow lets go on the group's wheel or when its time is up.
  mutating func watchTheTow() {
    guard let until = run?.towUntil else { return }
    let gap = groupTail.map { $0.distance - you.distance } ?? 0
    if time >= until || gap <= Self.towDoneM || !offersBottle { run?.towUntil = nil }
  }

  /// Your speed with the bottle's pull: while towing, at least the group's last rider's speed and a closing speed that
  /// eases as you near their wheel. Only your place on the road changes; your power, draft and the trainer don't.
  public func towed(_ speed: Double) -> Double {
    guard let until = run?.towUntil, time < until, let tail = groupTail else { return speed }
    let gap = tail.distance - you.distance
    guard gap > Self.towDoneM else { return speed }
    return max(speed, tail.speed + min(Self.towCloseMax, (gap - Self.towDoneM) * 0.25))
  }

  /// Times the sticky bottle was taken in this event.
  public var bottlesTaken: Int { run?.bottles ?? 0 }
}
