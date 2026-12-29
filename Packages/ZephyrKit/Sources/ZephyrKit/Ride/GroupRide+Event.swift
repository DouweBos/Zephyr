import Foundation

/// An event ridden as a group ride: who's in it, where it ends, and what's been won so far.
nonisolated public struct EventRun: Hashable, Sendable {
  public let kind: RideEvent.Kind
  public let name: String
  /// Route metres where the gun goes, where the neutral roll-out ends, and the line.
  public let startM: Double
  public let rollOutM: Double
  public let finishM: Double
  /// The field's median FTP per kilo, which the race's pace is set from, and the pace's scale for the race's length.
  let fieldWkg: Double
  var paceScale = 1.0
  /// The line is at the top of the route's last climb rather than the end of its laps.
  public var isSummitFinish = false
  public internal(set) var finishTimes: [Int: Double] = [:]
  public internal(set) var finishOrder: [Int] = []
  public internal(set) var sprintPoints: [Int: Int] = [:]
  public internal(set) var komPoints: [Int: Int] = [:]
  /// Each line (segment and lap) and who's crossed it, in order.
  var crossings: [String: [Int]] = [:]
  /// The lines won so far, newest last, for the banners.
  public internal(set) var lines: [LineResult] = []
  var last: [Int: Double] = [:]
  var surgeUntil = 0.0
  var nextSurgeAt = 150.0
  /// A group ride's fence: when you went past it, and when you left the event for riding off the front.
  var fenceSince: Double?
  var leftAt: Double?
  /// The sticky bottle: towing until, ready again at, and how often it was taken.
  var towUntil: Double?
  var bottleReadyAt = 0.0
  var bottles = 0
  /// Where you were at the gun, for your average pace to the line.
  var yourStartM = 0.0
  /// The riders you picked as rivals, by id.
  var rivals: Set<Int> = []

  public var isRace: Bool { kind == .race }
  public var distanceM: Double { finishM - startM }
}

/// One sprint or KOM line crossed: its name, the lap, and the points given so far.
nonisolated public struct LineResult: Hashable, Sendable, Identifiable, Codable {
  public let key: String
  public let name: String
  public let kind: Segment.Kind
  public let lap: Int
  public internal(set) var top: [Scorer]
  public var id: String { key }

  public init(key: String, name: String, kind: Segment.Kind, lap: Int, top: [Scorer]) {
    self.key = key
    self.name = name
    self.kind = kind
    self.lap = lap
    self.top = top
  }

  public struct Scorer: Hashable, Sendable, Codable {
    public let name: String
    public let points: Int
    public let isYou: Bool

    public init(name: String, points: Int, isYou: Bool) {
      self.name = name
      self.points = points
      self.isYou = isYou
    }
  }

  public var yours: Scorer? { top.first(where: \.isYou) }
}

nonisolated extension GroupRide {
  /// The bunch's pace in a race, as shares of the field's median FTP per kilo, held by the rider at its front (convention:
  /// Zephyr, tuned so the bunch rides at the race's intensity in `EventRaceTests`): steady, a surge every few minutes,
  /// harder over the last 3 km.
  public static let racePaceShare = 1.12
  public static let raceSurgeShare = 1.35
  public static let surgeS = 20.0...40.0
  public static let surgeGapS = 120.0...300.0
  public static let finaleM = 3000.0
  public static let finaleShare = 1.1
  public static let chaseShare = 1.08
  public static let leadOutM = 400.0
  /// Over the last 400 m the front rider sits up to this share, so the line is the sprinters' or the break's.
  public static let leadOutShare = 0.7
  /// The neutral roll-out: the first kilometre (or 10% of a short race) at 30 km/h, as behind a race director's car, up
  /// to 80% of the field's median FTP per kilo on a climb, so nobody's dropped before the flag.
  public static let rollOutM = 1000.0
  public static let rollOutSpeed = 30 / 3.6
  public static let rollOutShare = 0.8
  /// A race's pen: rows this far apart, riders this far apart across the right half of the road, you halfway back.
  public static let penRowM = 2.0
  public static let penSpacingM = 0.9
  static let penColumns = 3
  /// Climbers attack over the last 500 m of a KOM, sprinters go from 300–150 m out, and everyone left with a quarter of
  /// their reserve sprints from 450 m before the finish.
  static let komAttackM = 500.0
  static let komAttackChance = 0.06
  static let breakawayChance = 0.003
  static let finaleSprintM = 150.0...450.0
  /// A race field: 70% from your category, 15% each from the ones above and below.
  static let ownCategoryShare = 0.7

  /// A ride that is `event`: its field of bots round your FTP and category, on the road at `distance` (the start).
  public init(event: RideEvent, route: Route, yourKg: Double, yourFTP: Double, at distance: Double, seed: UInt64) {
    self.init(seed: seed, yourKg: yourKg, yourFTP: yourFTP, at: distance, isLoop: route.isLoop)
    var random = SeededRandom(seed: seed ^ 0xE7E4_7A11)
    var names = (Self.names + Self.fieldNames).shuffled(using: &random)
    let yours = RaceCategory.of(ftp: yourFTP, kg: yourKg)
    let yourWkg = yourFTP / max(yourKg, 1)
    var bots: [GroupRider] = []
    let count = max(4, event.fieldSize)
    for k in 0..<count {
      let kg = Double.random(in: 56...88, using: &random)
      let roll = Double.random(in: 0...1, using: &random)
      var wkg: Double
      switch event.kind {
      case .race:
        let category = roll < Self.ownCategoryShare ? yours
          : roll < (1 + Self.ownCategoryShare) / 2 ? (yours.above ?? yours) : (yours.below ?? yours)
        let range = category.range
        wkg = category == yours
          ? min(range.upperBound, max(range.lowerBound, yourWkg * Double.random(in: 0.88...1.14, using: &random)))
          : Double.random(in: range, using: &random)
      case .groupRide:
        let leader = event.leaderWattsPerKg ?? 2
        wkg = max(leader / 0.72, yourWkg) * Self.strengthSpread[k % Self.strengthSpread.count] * Double.random(in: 0.97...1.03, using: &random)
      case .groupWorkout:
        wkg = yourWkg * Self.strengthSpread[k % Self.strengthSpread.count] * Double.random(in: 0.97...1.03, using: &random)
      }
      wkg = min(Self.wattsPerKgRange.upperBound, max(Self.wattsPerKgRange.lowerBound, wkg))
      let name = names.isEmpty ? "Rider \(k + 1)" : names.removeFirst()
      var bot = GroupRider(id: k + 1, name: name, kg: kg, ftp: (wkg * kg).rounded(), distance: distance, lane: Self.yourLane,
                           pace: event.kind == .race ? Double.random(in: 0.85...0.92, using: &random) : Double.random(in: 0.6...0.75, using: &random),
                           reaction: Double.random(in: 0.4...1.2, using: &random), phase: Double.random(in: 0...(2 * .pi), using: &random))
      bot.category = RaceCategory.of(ftp: bot.ftp, kg: kg)
      bots.append(bot)
    }
    let wkgs = bots.map { $0.ftp / $0.kg }.sorted()
    let median = wkgs.isEmpty ? yourWkg : wkgs[wkgs.count / 2]
    // Races and group rides ride round a rider at the front holding the pace: the race's, or the leader's stated W/kg.
    if event.kind != .groupWorkout, !bots.isEmpty {
      let lead = bots.indices.max { bots[$0].ftp / bots[$0].kg < bots[$1].ftp / bots[$1].kg } ?? 0
      bots[lead].role = .pacePartner
      bots[lead].holdWattsPerKg = event.kind == .race ? median * Self.rollOutShare : event.leaderWattsPerKg ?? 2
      bots[lead].holdSpeed = event.kind == .race ? Self.rollOutSpeed : nil
      bots[lead].distance = distance + Self.rowM
    }
    let led = bots.contains { $0.role == .pacePartner }
    let group = bots.indices.filter { bots[$0].role == .group }.sorted { bots[$0].ftp > bots[$1].ftp }
    let front = led ? 0 : (group.count + 1) / 2
    let places = Array((0..<front).map { front - $0 }) + (1...(group.count + 2)).map { -$0 }.filter { !led || !Self.partnerPlaces.contains($0) }
    for (k, index) in group.enumerated() {
      bots[index].rank = places[k]
      bots[index].distance = distance + Double(places[k]) * Self.rowM
    }
    if event.kind == .race, let lead = bots.firstIndex(where: { $0.role == .pacePartner }) {
      let spots = Self.pen(count: bots.count, at: distance)
      for (spot, index) in zip(spots, [lead] + group) {
        bots[index].distance = spot.distance
        bots[index].lane = spot.lane
      }
    }
    if !isLoop, let rearmost = bots.map(\.distance).min(), rearmost < 0 {
      for k in bots.indices { bots[k].distance -= rearmost }
    }
    riders[0].category = yours
    riders = [riders[0]] + bots
    partnerIndex = riders.firstIndex { $0.role == .pacePartner }
    ridesYourWorkout = event.kind == .groupWorkout
    // A race's line is at the pen's front, ahead of you; other events start where you are.
    let line = distance + (event.kind == .race ? Self.penAheadM(count: bots.count) : 0)
    run = EventRun(kind: event.kind, name: event.name, startM: line, rollOutM: line + min(Self.rollOutM, event.distanceM * 0.1),
                   finishM: line + event.distanceM, fieldWkg: median)
    run?.isSummitFinish = event.isSummitFinish
    run?.yourStartM = distance
    // The pace is tuned on a half-hour race; longer ones are ridden easier, as their load curve says.
    if let minutes = EventLoadEstimate.estimate(event, ftp: median * 75, kg: 75)?.minutes {
      run?.paceScale = EventLoadEstimate.raceIntensity(minutes: Double(minutes)) / EventLoadEstimate.raceIntensity(minutes: 30)
    }
    drawnSlots = Array(1...min(Self.maxBots, riders.count - 1))
  }

  /// The pen's spots front to back for `count` riders round you at `distance`: rows of three across the right half of the road,
  /// as many ahead of you as behind, you at your own line.
  static func pen(count: Int, at distance: Double) -> [(distance: Double, lane: Double)] {
    let (columns, yourRow) = penShape(count: count)
    let rows = (count + columns) / columns
    var spots: [(distance: Double, lane: Double)] = []
    for row in 0..<(rows + 1) {
      for column in 0..<columns where !(row == yourRow && column == 0) {
        spots.append((distance + Double(yourRow - row) * Self.penRowM, Self.yourLane - Double(column) * Self.penSpacingM))
      }
    }
    return Array(spots.prefix(count))
  }

  /// The pen's columns and your row (0 the front) for `count` riders.
  static func penShape(count: Int) -> (columns: Int, yourRow: Int) {
    (Self.penColumns, (count + Self.penColumns) / Self.penColumns / 2)
  }

  /// How far the line is ahead of you in a pen of `count` riders: your rows to the front, and one more.
  public static func penAheadM(count: Int) -> Double {
    Double(penShape(count: max(4, count)).yourRow + 1) * penRowM
  }

  /// More invented riders, for fields bigger than a free ride's group.
  static let fieldNames = [
    "Aino Virta", "Bastien Leroy", "Cato Vermeer", "Dafne Rossi", "Emre Aslan", "Femke Bos", "Gael Moreau", "Hilde Strand",
    "Ivo Petrov", "Jana Dvorak", "Koen Smit", "Liv Berg", "Mateo Silva", "Nina Graf", "Olaf Nyberg", "Paz Romero",
    "Quinn Doyle", "Rosa Lind", "Sven Aalto", "Tess Kramer", "Uma Patel", "Viggo Dahl", "Wanda Kurz", "Xavi Soler"
  ]

  /// The riders the worlds draw, at most `maxBots`: every bot when the field fits, otherwise those nearest you (or the
  /// rider watched), each keeping their slot until they're far behind or ahead, so nobody changes kit in sight.
  public var drawn: [GroupRider] {
    guard riders.count - 1 > Self.maxBots else { return Array(bots) }
    return drawnSlots.map { riders[$0] }
  }

  static let drawnKeepM = 250.0

  mutating func redrawSlots() {
    guard riders.count - 1 > Self.maxBots else { return }
    let focus = focusID.flatMap { id in riders.firstIndex { $0.id == id } }
    let here = focus.map { riders[$0].distance } ?? you.distance
    let held = Set(drawnSlots)
    var waiting = riders.indices.dropFirst().filter { !held.contains($0) && riders[$0].isOnRoad }
      .sorted { abs(riders[$0].distance - here) < abs(riders[$1].distance - here) }
    for slot in drawnSlots.indices {
      let rider = riders[drawnSlots[slot]]
      guard abs(rider.distance - here) > Self.drawnKeepM, let next = waiting.first,
            abs(riders[next].distance - here) < abs(rider.distance - here) else { continue }
      drawnSlots[slot] = next
      waiting.removeFirst()
    }
    // The rider watched is always drawn, in place of whoever's furthest from them.
    if let focus, !drawnSlots.contains(focus),
       let far = drawnSlots.indices.max(by: { abs(riders[drawnSlots[$0]].distance - here) < abs(riders[drawnSlots[$1]].distance - here) }) {
      drawnSlots[far] = focus
    }
  }

  /// The camera follows `id` (nil: you again); the riders drawn gather round them at once.
  public mutating func focus(on id: Int?) {
    focusID = id == 0 ? nil : id
    redrawSlots()
  }

  /// Once a second in an event: lines and the finish, the pace at the front, and the race's moves.
  mutating func runEvent(route: Route) {
    guard var run else { return }
    redrawSlots()
    scoreLines(&run, route: route)
    if let k = partnerIndex, run.isRace, !riders[k].sitsUp {
      let pace = racePace(&run, at: riders[k].distance)
      riders[k].holdWattsPerKg = pace.wattsPerKg
      riders[k].holdSpeed = pace.speed
    }
    if run.isRace { raceMoves(run, route: route) }
    for k in riders.indices { run.last[riders[k].id] = riders[k].distance }
    self.run = run
  }

  /// The front rider's pace: a W/kg, or in the roll-out a speed with that W/kg its ceiling.
  func racePace(_ run: inout EventRun, at distance: Double) -> (wattsPerKg: Double, speed: Double?) {
    if distance < run.rollOutM {
      let ceiling = run.fieldWkg * Self.rollOutShare
      // Nobody goes clear before the flag: the front follows you while you're ahead of it.
      guard you.distance > distance, you.kg > 0 else { return (ceiling, Self.rollOutSpeed) }
      return (min(max(ceiling, you.power / you.kg), run.fieldWkg * 2), nil)
    }
    return (racingPace(&run, at: distance), nil)
  }

  func racingPace(_ run: inout EventRun, at distance: Double) -> Double {
    if time >= run.nextSurgeAt {
      run.surgeUntil = time + Self.surgeS.lowerBound + roll(0, Int(time), 11) * (Self.surgeS.upperBound - Self.surgeS.lowerBound)
      run.nextSurgeAt = time + Self.surgeGapS.lowerBound + roll(0, Int(time), 12) * (Self.surgeGapS.upperBound - Self.surgeGapS.lowerBound)
    }
    // Inside the last 400 m the front rider has done their work and leaves the line to the sprinters.
    if run.finishM - distance < Self.leadOutM { return run.fieldWkg * Self.leadOutShare }
    var share = (time < run.surgeUntil ? Self.raceSurgeShare : Self.racePaceShare) * run.paceScale
    if run.finishM - distance < Self.finaleM { share *= Self.finaleShare }
    let away = riders.contains { $0.isAway && $0.role == .group && $0.distance - distance > max(you.speed, 8) * 8 && !$0.sitsUp }
    if away { share *= Self.chaseShare }
    return run.fieldWkg * share
  }

  /// Who crossed a sprint or KOM line or the finish since the last second; points to the first six over each line.
  mutating func scoreLines(_ run: inout EventRun, route: Route) {
    let lapM = route.lengthM
    for k in riders.indices where riders[k].isOnRoad {
      let rider = riders[k]
      guard let before = run.last[rider.id], rider.distance > before else { continue }
      if run.isRace, lapM > 0 {
        for (index, line) in route.segments.enumerated() where line.segment.kind != .sector {
          let lap = ((before - line.endM) / lapM).rounded(.up)
          let at = lap * lapM + line.endM
          guard at > before, at <= rider.distance, at > run.rollOutM, at <= run.finishM else { continue }
          let key = "\(index)-\(Int(lap))"
          var crossed = run.crossings[key, default: []]
          crossed.append(rider.id)
          run.crossings[key] = crossed
          let points = EventPoints.points(forPlace: crossed.count)
          guard points > 0 else { continue }
          if line.segment.kind == .sprint { run.sprintPoints[rider.id, default: 0] += points } else { run.komPoints[rider.id, default: 0] += points }
          let scorer = LineResult.Scorer(name: rider.name, points: points, isYou: rider.isYou)
          if let i = run.lines.firstIndex(where: { $0.key == key }) {
            run.lines[i].top.append(scorer)
          } else {
            run.lines.append(LineResult(key: key, name: line.segment.name, kind: line.segment.kind,
                                        lap: Int(lap - ((run.startM / lapM).rounded(.down))) + 1, top: [scorer]))
          }
        }
      }
      // Out of the event, your line is a free ride's.
      if rider.isYou, run.leftAt != nil { continue }
      if run.finishTimes[rider.id] == nil, before < run.finishM, rider.distance >= run.finishM {
        let share = (run.finishM - before) / max(rider.distance - before, 0.01)
        run.finishTimes[rider.id] = time - 1 + share
        run.finishOrder.append(rider.id)
        run.finishOrder.sort { run.finishTimes[$0, default: 0] < run.finishTimes[$1, default: 0] }
        if !rider.isYou {
          riders[k].sitsUp = true
          riders[k].move = .none
          if k == partnerIndex {
            riders[k].holdWattsPerKg = 1.2
            riders[k].holdSpeed = nil
          }
        }
      }
    }
  }

  /// Climbers attack for the KOM, sprinters go for the line, one or two try their luck off the front, and the bunch
  /// sprints for the finish.
  mutating func raceMoves(_ run: EventRun, route: Route) {
    let tick = Int(time)
    for k in riders.indices.dropFirst() {
      switch riders[k].move {
      case .attack(let until) where until <= time: riders[k].move = .spent(until: time + 30)
      case .sprint(let until) where until <= time: riders[k].move = .spent(until: time + 20)
      case .breakaway(let until) where until <= time: riders[k].move = .spent(until: time + 60)
      case .spent(let until) where until <= time: riders[k].move = .none
      default: break
      }
    }
    let ready = riders.indices.dropFirst().filter {
      let rider = riders[$0]
      return rider.role == .group && rider.isOnRoad && !rider.sitsUp && rider.move == .none && inTouch(rider, among: riders)
        && rider.distance > run.rollOutM
    }
    let lapM = route.lengthM
    for k in ready {
      let rider = riders[k], wkg = rider.ftp / rider.kg
      let toFinish = run.finishM - rider.distance
      if Self.finaleSprintM.contains(toFinish), rider.reserve >= Self.reserveJ * 0.25 {
        riders[k].move = .sprint(until: time + 25)
        continue
      }
      let into = lapM > 0 ? rider.distance.truncatingRemainder(dividingBy: lapM) : rider.distance
      let lap = lapM > 0 ? Int(rider.distance / lapM) : 0
      for (index, line) in route.segments.enumerated() {
        let toLine = line.endM - into
        switch line.segment.kind {
        case .climb where toLine > 0 && toLine < Self.komAttackM && wkg >= run.fieldWkg && rider.reserve >= Self.reserveJ * 0.6:
          if roll(rider.id, tick, 21) < Self.komAttackChance { riders[k].move = .attack(until: time + 25 + roll(rider.id, tick, 22) * 25) }
        case .sprint where toLine > 150 && toLine < 300 && rider.reserve >= Self.reserveJ * 0.5:
          if roll(rider.id, lap * 100 + index, 23) < Self.sprintChance { riders[k].move = .sprint(until: time + Self.sprintS) }
        default: break
        }
        if riders[k].move != .none { break }
      }
      let breakaways = riders.filter { if case .breakaway = $0.move { true } else { false } }.count
      if riders[k].move == .none, breakaways < 2, toFinish > 5000, wkg >= run.fieldWkg * 0.97,
         rider.reserve >= Self.reserveJ * 0.8, roll(rider.id, tick, 24) < Self.breakawayChance {
        riders[k].move = .breakaway(until: time + 120 + roll(rider.id, tick, 25) * 180)
      }
    }
  }
}
