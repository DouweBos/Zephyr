import Foundation

nonisolated extension GroupRide {
  /// Joiners turn onto the road at a junction this far ahead of the group (out of the way of the camera, in sight soon).
  static let joinAheadM = 120.0...450.0
  /// Without junctions on a route, riders come and go this often.
  static let fallbackJunctionM = 3000.0
  /// Riders never turn off within this far of you: they leave out of the way.
  static let leaveClearM = 40.0
  /// A rider due to leave sits up this far before the junction they turn off at, drifting off the back to take it.
  static let sitUpM = 300.0
  /// A strong rider (at least 97% of your W/kg) with 90% of their reserve may attack up a 4.5% climb: a 5% chance each
  /// second, then nobody attacks again for 150 s.
  static let attackGrade = 0.045
  static let attackChance = 0.05
  static let attackGapS = 150.0
  /// Over the last 300–150 m of a sprint segment, half the group with half their reserve left go for the line.
  static let sprintChance = 0.5
  static let sprintS = 14.0
  /// Once a ride, 4–12 minutes in, on a flat road, one or two of the strongest go up the road for 4–7 minutes.
  static let breakawayS = 240.0...420.0

  /// The same draw for the same rider at the same moment: a deterministic share in 0..<1.
  func roll(_ id: Int, _ tick: Int, _ salt: UInt64) -> Double {
    var random = SeededRandom(seed: seed &* 0x9E37_79B9 ^ UInt64(id) << 40 ^ UInt64(truncatingIfNeeded: tick) << 8 ^ salt)
    return Double(random.next() >> 11) / Double(1 << 53)
  }

  /// Junctions in route metres within reach of `distance`: this lap's and the next round a loop.
  func junctions(on route: Route, near distance: Double) -> [Double] {
    let marks = route.junctionsM.isEmpty
      ? Array(stride(from: Self.fallbackJunctionM, to: route.lengthM, by: Self.fallbackJunctionM)) : route.junctionsM
    guard isLoop, route.lengthM > 0 else { return marks }
    let base = (distance / route.lengthM).rounded(.down) * route.lengthM
    return marks.map { base + $0 } + marks.map { base + route.lengthM + $0 }
  }

  /// Once a second: joiners turn onto the road at a junction ahead, leavers turn off at the next one they reach.
  mutating func comeAndGo(route: Route) {
    let anchor = riders[anchorIndex]
    for k in riders.indices.dropFirst() {
      let rider = riders[k]
      if !rider.isOnRoad, let after = rider.joinsAfter, time >= after {
        let ahead = junctions(on: route, near: anchor.distance).first {
          Self.joinAheadM.contains($0 - anchor.distance) && (isLoop || $0 <= route.lengthM)
        }
        guard let ahead else { continue }
        riders[k].isOnRoad = true
        riders[k].joinsAfter = nil
        riders[k].rank = freeRank()
        riders[k].distance = ahead
        riders[k].speed = anchor.speed * 0.85
        riders[k].heardSpeed = anchor.speed
        riders[k].power = rider.ftp * rider.pace
        riders[k].lane = Self.band(route: route, at: ahead).right
        // One at a time, so two joiners never turn onto the road in the same spot.
        return
      } else if rider.isOnRoad, let after = rider.leavesAfter, time >= after {
        let marks = junctions(on: route, near: rider.distance)
        if !rider.sitsUp, marks.contains(where: { (0...Self.sitUpM).contains($0 - rider.distance) }) {
          riders[k].sitsUp = true
        } else if rider.sitsUp, abs(rider.distance - riders[0].distance) > Self.leaveClearM,
                  marks.contains(where: { $0 <= rider.distance && rider.distance - $0 < max(rider.speed, 1) * 1.05 }) {
          riders[k].isOnRoad = false
          riders[k].leavesAfter = nil
          riders[k].sitsUp = false
          riders[k].move = .none
        }
      }
    }
  }

  /// Once a second in a free ride: moves run out, strong riders attack climbs, sprint for the line, and once a ride a
  /// couple go up the road.
  mutating func makeMoves(route: Route) {
    let tick = Int(time), yourWkg = you.ftp / max(you.kg, 1)
    for k in riders.indices.dropFirst() {
      switch riders[k].move {
      case .attack(let until) where until <= time: riders[k].move = .spent(until: time + 40)
      case .sprint(let until) where until <= time: riders[k].move = .none
      case .breakaway(let until) where until <= time: riders[k].move = .spent(until: time + 90)
      case .spent(let until) where until <= time: riders[k].move = .none
      default: break
      }
    }
    let ready = riders.indices.dropFirst().filter {
      let rider = riders[$0]
      return rider.role == .group && rider.isOnRoad && rider.move == .none && inTouch(rider, among: riders)
    }
    if time >= nextMoveAt, !riders.contains(where: { if case .attack = $0.move { true } else { false } }) {
      for k in ready where riders[k].ftp / riders[k].kg >= yourWkg * 0.97 && riders[k].reserve >= Self.reserveJ * 0.9
        && route.smoothedGrade(at: riders[k].distance, ahead: 60) >= Self.attackGrade && roll(riders[k].id, tick, 1) < Self.attackChance {
        riders[k].move = .attack(until: time + 20 + roll(riders[k].id, tick, 2) * 25)
        nextMoveAt = time + Self.attackGapS
        break
      }
    }
    for (index, sprint) in route.segments.enumerated() where sprint.segment.kind == .sprint {
      for k in ready where riders[k].move == .none && riders[k].reserve >= Self.reserveJ * 0.5 {
        let lap = isLoop && route.lengthM > 0 ? (riders[k].distance / route.lengthM).rounded(.down) : 0
        let into = riders[k].distance - lap * route.lengthM
        guard into > sprint.endM - 300, into < sprint.endM - 150 else { continue }
        if roll(riders[k].id, Int(lap) * 100 + index, 3) < Self.sprintChance { riders[k].move = .sprint(until: time + Self.sprintS) }
      }
    }
    if !breakawayGone, time >= breakawayAt, ready.count >= 3, abs(route.smoothedGrade(at: you.distance, ahead: 200)) < 0.025 {
      let strongest = ready.filter { riders[$0].move == .none && riders[$0].ftp / riders[$0].kg >= yourWkg * 0.97
        && riders[$0].reserve >= Self.reserveJ * 0.6 && riders[$0].distance >= you.distance - 5 }.sorted { riders[$0].ftp / riders[$0].kg > riders[$1].ftp / riders[$1].kg }
      let until = time + Self.breakawayS.lowerBound + roll(0, tick, 4) * (Self.breakawayS.upperBound - Self.breakawayS.lowerBound)
      for k in strongest.prefix(roll(0, tick, 5) < 0.5 ? 1 : 2) { riders[k].move = .breakaway(until: until) }
      breakawayGone = true
    }
  }
}
