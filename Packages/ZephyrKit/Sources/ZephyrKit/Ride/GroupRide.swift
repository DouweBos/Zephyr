import Foundation

/// A group ride: you and a group drawn round your own strength on the same road, each moved by the power model with the
/// drag their place in the group saves them. Riders near you ride with you in formation (two abreast, single file on a
/// narrow track), answering your changes of pace after a moment; each can only surge while their reserve above FTP
/// lasts, so on climbs and attacks the weaker ones are dropped, and riders out of touch ride their own pace until the
/// road brings them back together. Riders join and leave at junctions, solo riders pass and get passed, and in a free
/// ride the strong ones attack on climbs, sprint for the line and go up the road. With a pace partner the group rides
/// with them at their set W/kg instead. The same seed always gives the same group.
nonisolated public struct GroupRide: Hashable, Sendable {
  public internal(set) var riders: [GroupRider]
  public internal(set) var time = 0.0
  let isLoop: Bool
  let seed: UInt64
  /// The pace partner's place in `riders`, when riding with one: the group then rides round them, not you.
  var partnerIndex: Int?
  /// The pace partner is easing up to bring you back into their group after you were dropped.
  public internal(set) var partnerWaits = false
  /// When the partner began easing, and whether they've ridden on after waiting their longest for you.
  var partnerWaitedSince: Double?
  var partnerRodeOn = false
  /// In a workout the group rides your workout with you: riders in touch match your efforts without spending their
  /// reserve, so intervals never shed them and recoveries never leave you behind; out of touch they ride their own pace.
  public var ridesYourWorkout = false
  /// When the next attack or breakaway may go, and whether the ride's breakaway has gone.
  var nextMoveAt = 90.0
  var breakawayAt: Double
  var breakawayGone = false
  /// The event this ride is, when it's one: its field, line points, finish and results.
  public internal(set) var run: EventRun?
  /// Which riders the worlds draw when the field is bigger than they carry, by slot (see `drawn`).
  var drawnSlots: [Int] = []
  /// The rider the camera follows when it isn't you (watching a race after your line): the worlds draw those round them.
  public internal(set) var focusID: Int?

  /// Bots within this many metres of you ride with you; further off they ride their own pace.
  public static let contactM = 150.0
  /// W′, the work above FTP a bot can spend before they're down to holding FTP.
  public static let reserveJ = 18_000.0
  /// W′ comes back exponentially below FTP, faster the further below (Skiba 2012 [E23]): τ = 546·e^(−0.01·DCP) + 316 s.
  public static func recoveryTau(below: Double) -> Double { 546 * exp(-0.01 * max(0, below)) + 316 }

  /// W′ balance after `dt` at `power`: spent joule for joule above FTP, won back below it with Skiba's time constant.
  public static func reserve(_ reserve: Double, power: Double, ftp: Double, dt: Double) -> Double {
    guard power <= ftp else { return max(0, reserve - (power - ftp) * dt) }
    return reserve + (reserveJ - reserve) * (1 - exp(-dt / recoveryTau(below: ftp - power)))
  }
  /// The hardest a bot rides with reserve left, and the least they ride in a group on the flat or uphill.
  public static let surgeShare = 1.6
  public static let emptyShare = 0.95
  public static let floorShare = 0.45
  /// Their power answers what they want over this time constant, so nobody jumps.
  public static let powerSettleS = 0.7
  /// Riders keep to the right-hand half of the road, between the centre line's margin and the kerb.
  public static let laneRange = 1.2...4.3
  public static let yourLane = 3.75
  public static let maxLaneSpeed = 0.8
  /// How close beside another rider anyone rides (handlebar to handlebar).
  public static let shoulderM = 0.7
  /// Wheels closer than this side to side are in line: one rider can't ride through the other, only steer round.
  public static let wheelOverlapM = 0.4
  /// A wheel within this far ahead and this far to one side is one to follow.
  public static let followM = 6.0
  /// Within this many metres of their place a rider lets the group carry them rather than chasing it: no surging.
  public static let placeSlackM = 0.5
  /// A rider about to turn off sits up to this share of FTP and drifts off the back.
  public static let leavingShare = 0.4
  /// Down descents steeper than this, riders in the group coast unless they've fallen this far behind their place.
  public static let coastGrade = -0.03
  public static let descentSlackM = 8.0

  public init(seed: UInt64 = 1, yourKg: Double, yourFTP: Double, at distance: Double, isLoop: Bool = true,
              partner: PacePartner? = nil) {
    self.isLoop = isLoop
    self.seed = seed
    var bots = Self.roster(seed: seed, yourKg: yourKg, yourFTP: yourFTP, at: distance, isLoop: isLoop, partner: partner)
    // An open road starts where you do: nobody can wait behind its start.
    if !isLoop, let rearmost = bots.filter(\.isOnRoad).map(\.distance).min(), rearmost < 0 {
      for k in bots.indices { bots[k].distance -= rearmost }
    }
    riders = [GroupRider(id: 0, name: "You", kg: yourKg, ftp: yourFTP, distance: distance, lane: Self.yourLane, role: .you)] + bots
    partnerIndex = riders.firstIndex { $0.role == .pacePartner }
    var random = SeededRandom(seed: seed ^ 0xB4EA_CA11)
    breakawayAt = Double.random(in: 240...720, using: &random)
  }

  public var you: GroupRider { riders[0] }
  /// Every bot, on the road or not, in a fixed order the worlds dress them by.
  public var bots: ArraySlice<GroupRider> { riders.dropFirst() }
  public var pacePartner: GroupRider? { partnerIndex.map { riders[$0] } }
  /// Who the group rides round: the pace partner when there is one, otherwise you.
  var anchorIndex: Int { partnerIndex ?? 0 }

  /// One step of `dt` seconds: you are where your own physics put you; the bots ride, everyone steers, and each
  /// rider's draft is worked out for the next step.
  public mutating func step(route: Route, distance: Double, speed: Double, power: Double, dt: Double) {
    let was = time
    time += dt
    riders[0].distance = distance
    riders[0].speed = speed
    riders[0].power = power
    let everySecond = Int(time) != Int(was)
    if everySecond {
      if run == nil { comeAndGo(route: route) }
      reRank(route: route)
      if run?.kind != .race { watchForYou() }
      watchTheFence()
      watchTheTow()
    }
    if everySecond, run != nil { runEvent(route: route) }
    if everySecond, run == nil, !ridesYourWorkout, partnerIndex == nil { makeMoves(route: route) }
    for k in riders.indices.dropFirst() where riders[k].isOnRoad { ride(k, route: route, dt: dt) }
    let before = riders
    for k in riders.indices { steer(k, among: before, route: route, dt: dt) }
    keepWheelsApart(route: route)
    let spots = riders.filter(\.isOnRoad).map(\.spot)
    for k in riders.indices where riders[k].isOnRoad {
      riders[k].draft = Drafting.saving(at: riders[k].spot, among: spots.filter { $0 != riders[k].spot })
    }
  }

  mutating func ride(_ k: Int, route: Route, dt: Double) {
    var bot = riders[k]
    let anchor = riders[anchorIndex]
    let grade = route.smoothedGrade(at: bot.distance, ahead: 30)
    let physics = RidePhysics(riderKg: bot.kg)
    // Riders push on uphill and ease off down, and their effort drifts over minutes.
    let effort = 1 + min(0.35, max(-0.7, grade * 4))
    let wave = 1 + 0.08 * sin(time * 0.021 + bot.phase) + 0.04 * sin(time * 0.077 + bot.phase * 2)
    var floor = grade < Self.coastGrade ? 0 : bot.ftp * Self.floorShare * effort
    var ceiling = bot.reserve > 0 ? bot.ftp * Self.surgeShare : bot.ftp * Self.emptyShare
    let leaving = bot.isLeaving
    // Once a race's front rider is over the line, the rest race their own way to it.
    let inTouch = bot.role == .group && !leaving && abs(anchor.distance - bot.distance) < Self.contactM
      && !(anchor.sitsUp && run != nil)
    let was = bot.distance
    bot.heardSpeed += (anchor.speed - bot.heardSpeed) * (1 - exp(-dt / bot.reaction))
    var want = bot.ftp * (leaving ? Self.leavingShare : bot.pace) * effort * wave
    var shortOfPlace = true
    switch bot.move {
    case .attack: want = bot.ftp * 1.4
    case .sprint: want = bot.ftp * Self.surgeShare
    case .breakaway: want = bot.ftp * 0.98 * (1 + 0.03 * sin(time * 0.05 + bot.phase))
    case .spent: ceiling = min(ceiling, bot.ftp * 0.85)
    case .none: break
    }
    if let hold = bot.holdWattsPerKg {
      want = hold * bot.kg * PacePartner.shape(grade: grade) * (1 + 0.02 * sin(time * 0.05 + bot.phase))
        * (partnerWaits ? Self.catchUpShare : 1)
      if let speed = bot.holdSpeed { want = min(hold * bot.kg, physics.steadyPower(speed: speed, grade: grade, draft: bot.draft)) }
      floor = 0
      ceiling = .infinity
    } else if inTouch, !bot.isAway {
      let held = holdPlace(bot, anchor: anchor, grade: grade, route: route, physics: physics)
      want = held.power
      shortOfPlace = held.behind > 1
      // Holding a place, they can ease right off to drop back into it.
      floor = 0
      if ridesYourWorkout {
        ceiling = max(ceiling, want)
      }
      // Sitting in down a descent: coast rather than soft-pedal, unless moving up past someone.
      if grade < Self.coastGrade, held.behind < Self.descentSlackM, bot.passingID == nil { want = 0 }
    }
    let target = min(ceiling, max(floor, want))
    bot.power += (target - bot.power) * (1 - exp(-dt / Self.powerSettleS))
    if (ridesYourWorkout && inTouch) || bot.holdWattsPerKg != nil {
      bot.reserve = Self.reserveJ
    } else {
      bot.reserve = Self.reserve(bot.reserve, power: bot.power, ftp: bot.ftp, dt: dt)
    }
    bot.speed = physics.advance(speed: bot.speed, power: bot.power, grade: grade, draft: bot.draft, dt: dt)
    bot.distance += bot.speed * dt
    if !isLoop { bot.distance = min(bot.distance, route.lengthM) }
    bot.isBlocked = false
    // Nobody rides through the wheel in front: they're held behind it until they steer round. Someone already alongside
    // is steered apart instead.
    // The pace partner's group rides round them, so it gives way rather than holding them up.
    for other in riders where other.isOnRoad && other.id != bot.id && !(bot.isPacePartner && other.role == .group) {
      let ahead = other.distance - bot.distance, limit = Drafting.bikeLengthM + 0.2
      if ahead > 0, ahead < limit, other.distance - was >= limit, abs(other.lane - bot.lane) < Self.wheelOverlapM {
        bot.distance = other.distance - Drafting.bikeLengthM - 0.2
        bot.isBlocked = true
        bot.blockedBy = other.id
        bot.speed = min(bot.speed, other.speed)
      }
    }
    // Held on and off while waiting behind a wheel still counts as held; held at their own place is just following.
    bot.blockedS = bot.isBlocked && shortOfPlace ? bot.blockedS + dt : max(0, bot.blockedS - dt / 4)
    riders[k] = bot
  }

  /// The power to hold their formation place round the anchor: answer the anchor's speed, close slowly on the place
  /// past a little slack, and never ride up onto the wheel in front.
  private func holdPlace(_ bot: GroupRider, anchor: GroupRider, grade: Double, route: Route, physics: RidePhysics) -> (power: Double, behind: Double) {
    let steep = min(1, max(0, grade / 0.08))
    let band = Self.band(route: route, at: bot.distance, ahead: max(Self.lookaheadMinM, bot.speed * Self.lookaheadS))
    let drift = 0.4 * sin(time * 0.03 + bot.phase)
    let place = Self.place(rank: bot.rank, band: band, anchor: anchor.distance, stretch: 1 + 1.5 * steep).distance + drift
    let error = place - bot.distance
    let slack = error > 0 ? max(0, error - Self.placeSlackM) : min(0, error + Self.placeSlackM)
    var goal = max(0, bot.heardSpeed + min(1.5, max(-1.2, slack * 0.2)))
    let wheel = riders.filter {
      $0.isOnRoad && $0.id != bot.id && abs($0.lane - bot.lane) < Self.wheelOverlapM && $0.distance > bot.distance
        && $0.distance - bot.distance < Self.followM
    }.min { $0.distance < $1.distance }
    // Held up, they wait for a gap rather than push into the wheel.
    if bot.isBlocked { goal = min(goal, bot.speed) }
    // Single file, someone alongside whose wheel is their place: ease back to drop in behind rather than sit level.
    if band.abreast == 1, let beside = riders.first(where: {
      $0.isOnRoad && $0.id != bot.id && abs($0.distance - bot.distance) < Self.alongsideM && $0.distance >= place
        && abs($0.lane - bot.lane) < 1.2
    }) {
      goal = min(goal, max(0, beside.speed - 0.5))
    }
    if let wheel {
      let room = wheel.distance - bot.distance - (Drafting.bikeLengthM + 0.45)
      goal = min(goal, max(0, wheel.speed + room * 0.6))
    }
    // Gaining speed over about two seconds, never more than 0.6 m/s at a time, so nobody lunges.
    let accelerate = (physics.massKg + 1) * min(0.6, max(-0.6, goal - bot.speed)) / 2 * max(bot.speed, 1)
    return (physics.steadyPower(speed: goal, grade: grade, draft: bot.draft) + accelerate, error)
  }

  /// The riders on the road nearest you, front to back, with their gaps in seconds at your speed (positive ahead).
  public func standings(limit: Int = 8) -> [GroupStanding] {
    let you = self.you, pace = max(you.speed, 4), rivals = rivalIDs
    let nearest = riders.filter(\.isOnRoad).sorted { abs($0.distance - you.distance) < abs($1.distance - you.distance) }.prefix(limit)
    return nearest.sorted { $0.distance > $1.distance }.map {
      GroupStanding(id: $0.id, name: $0.name, wattsPerKg: $0.wattsPerKg, gapSeconds: ($0.distance - you.distance) / pace,
                    isYou: $0.isYou, isPacePartner: $0.isPacePartner, isRival: rivals.contains($0.id))
    }
  }

  /// The pace partner's gap to you in seconds at your speed, for the HUD.
  public var partnerStatus: PacePartnerStatus? {
    guard run?.kind != .race, run?.leftAt == nil, let partner = pacePartner, let hold = partner.holdWattsPerKg else { return nil }
    return PacePartnerStatus(name: partner.name, wattsPerKg: hold, gapSeconds: (partner.distance - you.distance) / max(you.speed, 4),
                             isWaiting: partnerWaits, pace: partner.partnerPace)
  }
}
