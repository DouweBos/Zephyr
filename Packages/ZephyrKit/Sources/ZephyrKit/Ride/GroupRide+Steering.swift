import Foundation

nonisolated extension GroupRide {
  /// Where a group rides across the road: two abreast where it's wide enough, single file on a gravel track or the
  /// boardwalk, in lane metres (`GroupRider.lane`) at the rider's own distance.
  public struct LaneBand: Hashable, Sendable {
    public let left: Double
    public let right: Double
    public var abreast: Int { right - left > 0.1 ? 2 : 1 }
    public var middle: Double { (left + right) / 2 }
  }

  /// Two abreast needs this half-width of road; anything narrower rides single file.
  public static let twoAbreastHalfWidthM = 2.6
  /// The two lines of a pair sit this far apart, comfortably more than handlebar to handlebar.
  public static let pairSpacingM = 0.9
  /// Rows of the formation sit this far apart, wheel to wheel plus a little air; they stretch out on climbs.
  public static let rowM = 2.4
  /// Riders look this many seconds of road ahead (at least `lookaheadMinM`), so they fall into line before a track
  /// narrows rather than at it.
  public static let lookaheadS = 2.5
  public static let lookaheadMinM = 10.0
  /// A wheel this close to one's own line is one to tuck in behind.
  public static let followSideM = 0.6
  /// Solo riders ride this far outside the group's left line.
  public static let soloOffsetM = 1.0
  /// Riders closer than this along the road are alongside: wheels overlapping, so nobody steers into them.
  public static let alongsideM = 1.5
  /// Lane changes: at most `maxLaneSpeed` across, gained at this rate, so nobody darts sideways.
  public static let laneAccel = 1.0

  /// The band at `distance`, narrowed to what the road `ahead` metres on allows.
  public static func band(route: Route, at distance: Double, ahead: Double = 0) -> LaneBand {
    let halfWidth = min(route.halfWidth(at: distance), route.halfWidth(at: distance + ahead))
    let shift = route.laneShift(at: distance)
    if halfWidth >= twoAbreastHalfWidthM {
      // On a main road the pair rides the cycle lane (your line at its right); on a lane, the middle of its right half.
      let middle = min(3.4, halfWidth - 1.1) + shift
      return LaneBand(left: middle - pairSpacingM / 2, right: middle + pairSpacingM / 2)
    }
    let line = halfWidth * 0.45 + shift
    return LaneBand(left: line, right: line)
  }

  /// A formation place round `anchor`: two abreast, rows ahead of you (positive ranks, the right of each row first,
  /// in your line) and from the place beside you back (negative ranks: beside you, then your wheel, then beside that);
  /// single file, one behind another. Rows stretch out by up to 150% on climbs.
  static func place(rank: Int, band: LaneBand, anchor: Double, stretch: Double) -> (distance: Double, lane: Double) {
    guard band.abreast == 2 else { return (anchor + Double(rank) * rowM * stretch, band.middle) }
    let m = abs(rank)
    let row = pairRow(rank)
    let right = rank > 0 ? m % 2 == 1 : m % 2 == 0
    return (anchor + Double(row) * rowM * stretch, right ? band.right : band.left)
  }

  /// The row of a place two abreast: 1 for the pair in front of you, 0 beside you, −1 behind.
  static func pairRow(_ rank: Int) -> Int { rank > 0 ? (rank + 1) / 2 : -(abs(rank) / 2) }

  /// Towards their place or their own line, onto a wheel in front; out round a wheel they're closing on; away from
  /// anyone alongside. Lane changes ease in and out.
  mutating func steer(_ k: Int, among all: [GroupRider], route: Route, dt: Double) {
    let rider = all[k]
    guard rider.isOnRoad else { return }
    let band = Self.band(route: route, at: rider.distance, ahead: max(Self.lookaheadMinM, rider.speed * Self.lookaheadS))
    let lanes = Self.lanes(route: route, at: rider.distance)
    var goal = band.right
    // Solo riders keep a line of their own a metre outside the group's, passing it or being passed without a tangle.
    // The pace partner holds the right of the pair, the line their group forms round.
    let ownLine = rider.role == .solo ? max(lanes.lowerBound + 0.1, band.left - Self.soloOffsetM)
      : rider.isPacePartner ? band.right : nil
    let place = formationLane(of: rider, band: band, among: all)
    let formation = place ?? ownLine
    if let formation { goal = formation }
    let ahead = all.filter {
      $0.isOnRoad && $0.id != rider.id && $0.distance - rider.distance > Drafting.bikeLengthM + 0.1
        && $0.distance - rider.distance < Self.followM
    }
    // Out of formation riders (you included) tuck in behind a wheel in their line; in formation they keep their own.
    if formation == nil, let wheel = ahead.filter({ abs($0.lane - rider.lane) < Self.followSideM }).min(by: { $0.distance < $1.distance }) {
      goal = wheel.lane
    }
    // A wheel close in front of the line they want is one to go round while they're closing on it, stuck behind it or
    // short of their place; once out beside it they hold that line until they're past or no longer need to be.
    let behindPlace = place != nil
      && Self.place(rank: rider.rank, band: band, anchor: all[anchorIndex].distance, stretch: 1).distance > rider.distance + 1
    func wantsPast(_ wheel: GroupRider) -> Bool {
      // You stay on a wheel until you'd run into it; the bots go round when they need to.
      if rider.isYou { return rider.speed > wheel.speed + 0.3 && wheel.distance - rider.distance < Drafting.bikeLengthM + 0.6 }
      // Single file the group holds its line; only someone stuck behind a slower wheel goes round.
      if band.abreast == 1, place != nil { return rider.blockedS > 1 }
      return rider.speed > wheel.speed + 0.2 || behindPlace || rider.blockedS > 0.3
    }
    if let id = rider.passingID, let wheel = all.first(where: { $0.id == id }), wheel.isOnRoad, wantsPast(wheel),
       wheel.distance > rider.distance - 0.5, wheel.distance - rider.distance < Drafting.bikeLengthM + 1.5 {
      goal = rider.passingLane
    } else if let wheel = ahead.filter({ abs($0.lane - goal) < Self.shoulderM + 0.1 && $0.distance - rider.distance < Drafting.bikeLengthM + 1.2 })
      .min(by: { $0.distance < $1.distance }), wantsPast(wheel) {
      let room = { (lane: Double) in
        all.filter { $0.isOnRoad && $0.id != rider.id && abs($0.distance - rider.distance) < 3 }.map { abs($0.lane - lane) }.min() ?? 9
      }
      let left = wheel.lane - Self.shoulderM - 0.15, right = wheel.lane + Self.shoulderM + 0.15
      let leftOK = lanes.contains(left), rightOK = lanes.contains(right)
      goal = rightOK && (!leftOK || room(right) >= room(left)) ? right : left
      riders[k].passingID = wheel.id
      riders[k].passingLane = goal
    } else {
      riders[k].passingID = nil
    }
    var push = 0.0
    for other in all where other.isOnRoad && other.id != rider.id && abs(other.distance - rider.distance) < Self.alongsideM {
      let apart = rider.lane - other.lane
      // Never steer into someone alongside; the pace partner's group makes room for them instead.
      if rider.isPacePartner, other.role == .group { continue }
      goal = apart < 0 ? min(goal, other.lane - Self.shoulderM) : max(goal, other.lane + Self.shoulderM)
      // Bots make room for you; you only keep clear of them.
      guard !rider.isYou, abs(apart) < Self.shoulderM else { continue }
      let away = apart == 0 ? (rider.id < other.id ? -1.0 : 1.0) : (apart > 0 ? 1.0 : -1.0)
      push += (Self.shoulderM - abs(apart)) * away * 3
    }
    // Onto a line the road ahead leaves room for: out of a tight corner's inside, in from a narrowing edge.
    let open = Self.lanes(route: route, at: rider.distance, ahead: max(Self.lookaheadMinM, rider.speed * Self.lookaheadS))
    goal = min(open.upperBound, max(open.lowerBound, goal))
    let wanted = min(Self.maxLaneSpeed, max(-Self.maxLaneSpeed, (goal - rider.lane) * 1.0))
    let change = min(Self.laneAccel * dt, max(-Self.laneAccel * dt, wanted - rider.laneSpeed))
    riders[k].laneSpeed = rider.laneSpeed + change
    let velocity = min(Self.maxLaneSpeed * 1.5, max(-Self.maxLaneSpeed * 1.5, riders[k].laneSpeed + push))
    // Lanes change only at their gentle rate; where the road squeezes faster than that, the pose keeps them on it.
    riders[k].lane = min(Self.laneRange.upperBound, max(Self.laneRange.lowerBound, rider.lane + velocity * dt))
  }

  /// A group rider's line in the formation while they ride with the group, nudged a few centimetres by their own habits.
  func formationLane(of rider: GroupRider, band: LaneBand, among all: [GroupRider]) -> Double? {
    guard rider.role == .group, !rider.isAway, inTouch(rider, among: all) else { return nil }
    let anchor = all[anchorIndex]
    return Self.place(rank: rider.rank, band: band, anchor: anchor.distance, stretch: 1).lane + 0.08 * sin(time * 0.05 + rider.phase)
  }

  func inTouch(_ rider: GroupRider, among all: [GroupRider]) -> Bool {
    !rider.isLeaving && abs(all[anchorIndex].distance - rider.distance) < Self.contactM
  }
}
