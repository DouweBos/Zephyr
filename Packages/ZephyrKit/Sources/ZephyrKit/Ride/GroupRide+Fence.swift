import Foundation

/// Off the front of a group ride: how far you're ahead of its leader, how far past the fence, and how long you have to
/// ease off before you leave the event.
nonisolated public struct FenceStatus: Hashable, Sendable, Codable {
  /// Your lead over the leader in seconds at your speed.
  public let aheadSeconds: Double
  public let pastFenceM: Double
  public let secondsLeft: Int

  public init(aheadSeconds: Double, pastFenceM: Double, secondsLeft: Int) {
    self.aheadSeconds = aheadSeconds
    self.pastFenceM = pastFenceM
    self.secondsLeft = secondsLeft
  }

  /// The countdown's last seconds: the warning becomes "ease off or you leave".
  public var isLastSeconds: Bool { secondsLeft <= Int(GroupRide.fenceLastS) }
}

nonisolated extension GroupRide {
  /// A group ride keeps to its leader's pace: more than this far ahead of them you're past the fence, and after this
  /// long past it you leave the event (convention: JOIN Ride's group-ride fence; unreviewed for the values).
  public static let fenceM = 50.0
  public static let fenceCountdownS = 30.0
  /// The countdown's final warning.
  public static let fenceLastS = 10.0

  /// Whether the fence applies: a group ride with its leader on the road, which you haven't left or finished.
  var watchesFence: Bool {
    guard let run, run.kind == .groupRide, run.leftAt == nil, run.finishTimes[0] == nil, pacePartner != nil else { return false }
    return true
  }

  /// Metres you're past the fence ahead of the leader; zero or less behind it.
  var pastFenceM: Double {
    guard let leader = pacePartner else { return 0 }
    return you.distance - leader.distance - Self.fenceM
  }

  /// Once a second in a group ride: past the fence the countdown runs, behind it it clears, run out you leave.
  mutating func watchTheFence() {
    guard watchesFence else { return }
    guard pastFenceM > 0 else {
      run?.fenceSince = nil
      return
    }
    let since = run?.fenceSince ?? time
    run?.fenceSince = since
    if time - since >= Self.fenceCountdownS { leaveEvent() }
  }

  /// You're out of the event: the group rides on without waiting for you and you ride on as a free ride.
  mutating func leaveEvent() {
    guard run != nil, run?.leftAt == nil else { return }
    run?.leftAt = time
    run?.fenceSince = nil
    run?.towUntil = nil
    stopWaiting(rodeOn: false)
  }

  /// The fence's countdown card, while you're past it.
  public var fenceStatus: FenceStatus? {
    guard watchesFence, let since = run?.fenceSince, let leader = pacePartner else { return nil }
    let left = max(0, Self.fenceCountdownS - (time - since))
    return FenceStatus(aheadSeconds: (you.distance - leader.distance) / max(you.speed, 4), pastFenceM: max(0, pastFenceM),
                       secondsLeft: Int(left.rounded(.up)))
  }

  /// You left the event (off the front past the fence), on the ride's clock.
  public var leftEventAt: Double? { run?.leftAt }
}
