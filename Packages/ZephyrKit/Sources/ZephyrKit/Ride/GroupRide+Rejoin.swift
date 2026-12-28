import Foundation

nonisolated extension GroupRide {
  /// Back on the road after the app closed mid-ride: the riders come up round you where you left off, placed round you as
  /// they were at the start, and the ride's clock picks up at `time`. A race can't be rejoined: its field rode on.
  public mutating func rejoin(at distance: Double, time: Double) {
    let shift = distance - riders[0].distance
    for k in riders.indices { riders[k].distance += shift }
    self.time = time
    nextMoveAt = max(nextMoveAt, time + 90)
    breakawayAt = max(breakawayAt, time + 240)
    run?.fenceSince = nil
  }
}
