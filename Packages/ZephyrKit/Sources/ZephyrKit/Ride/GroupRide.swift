import Foundation

/// A group ride: you and a handful of bots on the same road, each moved by the power model with the drag their place in
/// the group saves them. Bots near you ride with you, settling at their own spot in the group and answering your changes
/// of pace after a moment; each can only surge while their reserve above FTP lasts, so on climbs and attacks the weaker
/// ones are dropped, and riders out of touch ride their own pace until the road brings them back together. Everyone
/// steers for a wheel to sit on and round anyone alongside. The same seed always gives the same group.
nonisolated public struct GroupRide: Hashable, Sendable {
  public private(set) var riders: [GroupRider]
  public private(set) var time = 0.0
  private let isLoop: Bool
  /// In a workout the group rides your workout with you: riders in touch match your efforts without spending their
  /// reserve, so intervals never shed them and recoveries never leave you behind; out of touch they ride their own pace.
  public var ridesYourWorkout = false

  /// Bots within this many metres of you ride with you; further off they ride their own pace.
  public static let contactM = 150.0
  /// W′, the work above FTP a bot can spend before they're down to holding FTP.
  public static let reserveJ = 18_000.0
  /// W′ comes back at this share of the power under FTP.
  public static let recoveryShare = 0.4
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
  /// A wheel within this far ahead and this far to one side is one to follow.
  public static let followM = 6.0

  public init(seed: UInt64 = 1, count: Int = 7, yourKg: Double, yourFTP: Double, at distance: Double, isLoop: Bool = true) {
    self.isLoop = isLoop
    var bots = Self.bots(seed: seed, count: count, at: distance)
    // An open road starts where you do: nobody can wait behind its start.
    if !isLoop, let rearmost = bots.map(\.distance).min(), rearmost < 0 {
      for k in bots.indices { bots[k].distance -= rearmost }
    }
    riders = [GroupRider(id: 0, name: "You", kg: yourKg, ftp: yourFTP, distance: distance, lane: Self.yourLane)] + bots
  }

  public var you: GroupRider { riders[0] }
  public var bots: ArraySlice<GroupRider> { riders.dropFirst() }

  /// One step of `dt` seconds: you are where your own physics put you; the bots ride, everyone steers, and each
  /// rider's draft is worked out for the next step.
  public mutating func step(route: Route, distance: Double, speed: Double, power: Double, dt: Double) {
    time += dt
    riders[0].distance = distance
    riders[0].speed = speed
    riders[0].power = power
    for k in riders.indices.dropFirst() { ride(k, route: route, dt: dt) }
    let before = riders
    for k in riders.indices { steer(k, among: before, dt: dt) }
    let spots = riders.map(\.spot)
    for k in riders.indices {
      var others = spots
      others.remove(at: k)
      riders[k].draft = Drafting.saving(at: spots[k], among: others)
    }
  }

  private mutating func ride(_ k: Int, route: Route, dt: Double) {
    var bot = riders[k]
    let you = riders[0]
    let grade = route.smoothedGrade(at: bot.distance, ahead: 30)
    let physics = RidePhysics(riderKg: bot.kg)
    // Riders push on uphill and ease off down, and their effort drifts over minutes.
    let effort = 1 + min(0.35, max(-0.7, grade * 4))
    let wave = 1 + 0.08 * sin(time * 0.021 + bot.phase) + 0.04 * sin(time * 0.077 + bot.phase * 2)
    let floor = grade < -0.04 ? 0 : bot.ftp * Self.floorShare * effort
    var ceiling = bot.reserve > 0 ? bot.ftp * Self.surgeShare : bot.ftp * Self.emptyShare
    let inTouch = abs(you.distance - bot.distance) < Self.contactM
    let was = bot.distance
    bot.heardSpeed += (you.speed - bot.heardSpeed) * (1 - exp(-dt / bot.reaction))
    var want = bot.ftp * bot.pace * effort * wave
    if inTouch {
      // The group stretches out on climbs; riders drift about their spot, never far enough to run into your wheel.
      let steep = min(1, max(0, grade / 0.08))
      let drift = min(1.5, 0.2 * abs(bot.slot)) * sin(time * 0.03 + bot.phase)
      let spot = you.distance + bot.slot * (1 + 1.5 * steep) + drift
      let goal = max(0, bot.heardSpeed + min(2, max(-1.5, (spot - bot.distance) * 0.25)))
      let accelerate = (physics.massKg + 1) * (goal - bot.speed) / 2 * max(bot.speed, 1)
      want = physics.steadyPower(speed: goal, grade: grade, draft: bot.draft) + accelerate
      if ridesYourWorkout { ceiling = max(ceiling, want) }
    }
    let target = min(ceiling, max(floor, want))
    bot.power += (target - bot.power) * (1 - exp(-dt / Self.powerSettleS))
    if ridesYourWorkout && inTouch {
      bot.reserve = Self.reserveJ
    } else if bot.power > bot.ftp {
      bot.reserve = max(0, bot.reserve - (bot.power - bot.ftp) * dt)
    } else {
      bot.reserve = min(Self.reserveJ, bot.reserve + (bot.ftp - bot.power) * Self.recoveryShare * dt)
    }
    bot.speed = physics.advance(speed: bot.speed, power: bot.power, grade: grade, draft: bot.draft, dt: dt)
    bot.distance += bot.speed * dt
    if !isLoop { bot.distance = min(bot.distance, route.lengthM) }
    // Nobody rides through the wheel in front: they're held behind it until they steer round. Someone already alongside
    // is steered apart instead.
    for other in riders where other.id != bot.id {
      let ahead = other.distance - bot.distance, limit = Drafting.bikeLengthM + 0.2
      if ahead > 0, ahead < limit, other.distance - was >= limit, abs(other.lane - bot.lane) < Self.shoulderM - 0.05 {
        bot.distance = other.distance - Drafting.bikeLengthM - 0.2
        bot.speed = min(bot.speed, other.speed)
      }
    }
    riders[k] = bot
  }

  /// Towards their own line, or onto a wheel in front; out round a wheel they're closing on; away from anyone alongside.
  private mutating func steer(_ k: Int, among all: [GroupRider], dt: Double) {
    let rider = all[k]
    var goal = rider.isYou ? Self.yourLane : rider.homeLane
    let ahead = all.filter {
      $0.id != rider.id && $0.distance - rider.distance > Drafting.bikeLengthM + 0.1 && $0.distance - rider.distance < Self.followM
    }
    if let wheel = ahead.filter({ abs($0.lane - rider.lane) < 1.0 }).min(by: { $0.distance < $1.distance }) {
      goal = wheel.lane
      let gap = wheel.distance - rider.distance
      let closing = rider.speed > wheel.speed + 0.2 || (!rider.isYou && rider.slot > wheel.slot)
      if gap < Drafting.bikeLengthM + 1.2, closing {
        let room = { (lane: Double) in all.filter { abs($0.distance - rider.distance) < 3 }.map { abs($0.lane - lane) }.min() ?? 9 }
        let left = wheel.lane - Self.shoulderM - 0.15, right = wheel.lane + Self.shoulderM + 0.15
        let leftOK = Self.laneRange.contains(left), rightOK = Self.laneRange.contains(right)
        goal = rightOK && (!leftOK || room(right) >= room(left)) ? right : left
      }
    }
    var push = 0.0
    for other in all where other.id != rider.id && abs(other.distance - rider.distance) < Drafting.bikeLengthM + 0.3 {
      let apart = rider.lane - other.lane
      // Never steer into someone alongside.
      goal = apart < 0 ? min(goal, other.lane - Self.shoulderM - 0.05) : max(goal, other.lane + Self.shoulderM + 0.05)
      // Bots make room for you; you only keep clear of them.
      guard !rider.isYou, abs(apart) < Self.shoulderM else { continue }
      let away = apart == 0 ? (rider.id < other.id ? -1.0 : 1.0) : (apart > 0 ? 1.0 : -1.0)
      push += (Self.shoulderM - abs(apart)) * away * 3
    }
    let velocity = min(Self.maxLaneSpeed, max(-Self.maxLaneSpeed, (goal - rider.lane) * 1.2 + push))
    riders[k].lane = min(Self.laneRange.upperBound, max(Self.laneRange.lowerBound, rider.lane + velocity * dt))
  }

  /// The riders nearest you, front to back, with their gaps in seconds at your speed (positive ahead of you).
  public func standings(limit: Int = 8) -> [GroupStanding] {
    let you = self.you, pace = max(you.speed, 4)
    let nearest = riders.sorted { abs($0.distance - you.distance) < abs($1.distance - you.distance) }.prefix(limit)
    return nearest.sorted { $0.distance > $1.distance }.map {
      GroupStanding(id: $0.id, name: $0.name, wattsPerKg: $0.wattsPerKg, gapSeconds: ($0.distance - you.distance) / pace,
                    isYou: $0.isYou)
    }
  }
}
