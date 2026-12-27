import Foundation

nonisolated extension GroupRide {
  /// Invented riders; a seed picks the group from them.
  static let names = [
    "Mara Kessel", "Joost Verhagen", "Lena Ostrow", "Tomas Reyes", "Ines Duarte", "Pieter Hals", "Noor Basri", "Felix Arnaud",
    "Sanne Mol", "Ruben Oakes", "Ada Lindqvist", "Milo Ferrante", "Yara Haddad", "Kenji Morita", "Elif Kaya", "Bram de Wit",
    "Clara Voss", "Dario Conti", "Freya Holm", "Oskar Brandt", "Lucía Prado", "Wim Ketel", "Hana Novak", "Theo Marsh"
  ]
  /// The most bots a ride carries (group, joiners, solo riders and a pace partner): the worlds draw this many.
  public static let maxBots = 15
  /// The group round you: this many riders to start, a few more joining at junctions, and solo riders on their own ride.
  static let groupSize = 4...9
  static let joinerCount = 1...3
  static let soloCount = 2...3
  /// Group riders' FTPs as shares of yours: some weaker, some stronger, so a group exists at any level.
  static let strengthSpread: [Double] = [0.85, 0.9, 0.95, 1.0, 1.04, 1.09, 1.15, 1.24]
  static let wattsPerKgRange = 1.3...6.2
  /// Riding with a pace partner the places beside and behind them are kept clear: their wheel is yours.
  static let partnerPlaces: Set<Int> = [-1, -2]
  /// Formation places in the order joiners take them: one on the wheel in front of you, the rest ahead and behind.
  static let rankOrder = [1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6, 7, -7, 8]

  /// The bots a seed gives round a rider of `yourKg` and `yourFTP` (or round a pace partner): a group of 4–9 riding
  /// with you, 1–3 who join at junctions later, and 2–3 solo riders up and down the road.
  static func roster(seed: UInt64, yourKg: Double, yourFTP: Double, at distance: Double, isLoop: Bool,
                     partner: PacePartner?) -> [GroupRider] {
    var random = SeededRandom(seed: seed)
    var names = Self.names.shuffled(using: &random)
    let groupCount = Int.random(in: groupSize, using: &random)
    let joiners = Int.random(in: joinerCount, using: &random)
    let solos = Int.random(in: soloCount, using: &random)
    // With a pace partner the group rides at their pace, so it's drawn strong enough to hold it.
    let centre = partner.map { max($0.wattsPerKg / 0.72, yourFTP / yourKg) } ?? yourFTP / yourKg
    let spread = strengthSpread.shuffled(using: &random)
    var bots: [GroupRider] = []
    func next() -> Int { bots.count + 1 }
    func person() -> (name: String, kg: Double) { (names.removeFirst(), Double.random(in: 56...88, using: &random)) }

    for k in 0..<(groupCount + joiners) {
      let (name, kg) = person()
      let share = spread[k % spread.count] * Double.random(in: 0.97...1.03, using: &random)
      let wkg = min(wattsPerKgRange.upperBound, max(wattsPerKgRange.lowerBound, centre * share))
      let rank = 0
      var bot = GroupRider(id: next(), name: name, kg: kg, ftp: (wkg * kg).rounded(), distance: distance + Double(rank) * rowM,
                           lane: yourLane, pace: Double.random(in: 0.55...0.75, using: &random), rank: rank,
                           reaction: Double.random(in: 0.4...1.2, using: &random),
                           phase: Double.random(in: 0...(2 * .pi), using: &random))
      if k >= groupCount {
        bot.isOnRoad = false
        bot.joinsAfter = Double.random(in: 90...900, using: &random)
      } else if Double.random(in: 0...1, using: &random) < 0.25 {
        bot.leavesAfter = Double.random(in: 400...1800, using: &random)
      }
      bots.append(bot)
    }
    if let partner {
      let ftp = partner.wattsPerKg * PacePartner.kg / 0.72
      bots.append(GroupRider(id: next(), name: partner.name, kg: PacePartner.kg, ftp: ftp.rounded(), distance: distance + rowM,
                             lane: yourLane, role: .pacePartner, pace: 0.72, rank: 0, reaction: 0.8, phase: 1.3,
                             holdWattsPerKg: partner.wattsPerKg))
      bots[bots.count - 1].partnerPace = partner.pace
    }
    for k in 0..<solos {
      let (name, kg) = person()
      // Riders ahead go slower, so you catch them; riders behind faster, so they come past. An open road starts where
      // you do, so its solo riders are all ahead.
      let ahead = !isLoop || k % 2 == 0
      let gap = Double.random(in: 250...1100, using: &random)
      let wkg = min(wattsPerKgRange.upperBound, max(wattsPerKgRange.lowerBound, centre * Double.random(in: 0.85...1.2, using: &random)))
      let pace = ahead ? Double.random(in: 0.45...0.58, using: &random) : Double.random(in: 0.8...0.9, using: &random)
      bots.append(GroupRider(id: next(), name: name, kg: kg, ftp: (wkg * kg).rounded(), distance: distance + (ahead ? gap : -gap),
                             lane: yourLane - 0.3, role: .solo, pace: pace, reaction: 1,
                             phase: Double.random(in: 0...(2 * .pi), using: &random)))
    }
    // The strongest (in watts, which is what the wind takes) ride at the front; the weaker sit in at the back.
    let group = bots.indices.filter { bots[$0].role == .group && bots[$0].isOnRoad }.sorted { bots[$0].ftp > bots[$1].ftp }
    // A pace partner leads their group, in the wind, as Zwift's do; without one half the group rides ahead of you.
    let front = partner == nil ? (group.count + 1) / 2 : 0
    let places = Array((0..<front).map { front - $0 }) + (1...(group.count + 2)).map { -$0 }.filter { partner == nil || !Self.partnerPlaces.contains($0) }
    for (k, index) in group.enumerated() {
      bots[index].rank = places[k]
      bots[index].distance = distance + Double(places[k]) * rowM
    }
    return Array(bots.prefix(maxBots))
  }

  /// Once a second: places follow the road. A rider who's fallen well behind someone placed behind them (tired at the
  /// front, or boxed in) swaps places with them, so the work goes round and nobody fights through the group.
  mutating func reRank(route: Route) {
    let group = riders.indices.filter {
      riders[$0].role == .group && riders[$0].isOnRoad && !riders[$0].isAway && inTouch(riders[$0], among: riders)
    }
    for _ in 0..<3 {
      for a in group {
        for b in group where Self.pairRow(riders[a].rank) > Self.pairRow(riders[b].rank) && riders[a].distance < riders[b].distance - Self.swapM {
          (riders[a].rank, riders[b].rank) = (riders[b].rank, riders[a].rank)
        }
      }
    }
    // Held up behind someone of the group for a couple of seconds, they take each other's places.
    for a in group where riders[a].blockedS >= Self.stuckS {
      guard let b = riders.firstIndex(where: { $0.id == riders[a].blockedBy }), group.contains(b) else { continue }
      (riders[a].rank, riders[b].rank) = (riders[b].rank, riders[a].rank)
      riders[a].blockedS = 0
    }
    // Two riders side by side on each other's side of the road swap places rather than block each other.
    let anchor = riders[anchorIndex].distance
    func lane(_ k: Int, rank: Int) -> Double {
      Self.place(rank: rank, band: Self.band(route: route, at: riders[k].distance), anchor: anchor, stretch: 1).lane
    }
    for a in group {
      for b in group where a < b && abs(riders[a].distance - riders[b].distance) < Self.alongsideM {
        let (ra, rb) = (riders[a].rank, riders[b].rank)
        let now = abs(riders[a].lane - lane(a, rank: ra)) + abs(riders[b].lane - lane(b, rank: rb))
        let swapped = abs(riders[a].lane - lane(a, rank: rb)) + abs(riders[b].lane - lane(b, rank: ra))
        if swapped < now - 0.3 { (riders[a].rank, riders[b].rank) = (rb, ra) }
      }
    }
  }

  /// How far out of order two riders must be before they swap places: more than a pair riding side by side.
  static let swapM = 1.5
  static let stuckS = 2.0

  /// The next formation place nobody holds, for a rider joining the group.
  func freeRank() -> Int {
    let held = Set(riders.filter { $0.role == .group && $0.isOnRoad }.map(\.rank))
    let reserved: Set<Int> = partnerIndex == nil ? [] : Self.partnerPlaces
    let order = partnerIndex == nil ? Self.rankOrder : Self.rankOrder.filter { $0 < 0 }
    return order.first { !held.contains($0) && !reserved.contains($0) } ?? -9
  }
}
