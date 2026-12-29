import Foundation
@testable import ZephyrKit

/// A scripted ride through a group ride, as `ZephyrRideSession.tick` drives one (20 ticks a second: the group steps, your
/// physics on the road's surface with your draft and the sticky bottle's tow, the segment timer), with the rider's taps
/// at whole seconds. The Rust harness in crates/sim/tests/group.rs repeats it.
struct SimGroupScenario {
  var name: String
  var routeID: String
  var route: Route
  var inlineRoute = false
  var seed: UInt64
  var kg = 75.0
  var ftp = 260.0
  var startM = 0.0
  var partner: PacePartner?
  var ridesYourWorkout = false
  var seconds: Int
  var every = 10
  var event: RideEvent?
  var workout: (minutes: Int, intensity: Double)?
  /// `[second, watts]`, each holding until the next; a wobble rides on top of non-zero watts.
  var script: [[Double]]
  /// `[second, action]`: bottle, leave, rival:<id>, partner:<pace>, rejoin, watch:leader|next|rival, step:ahead|behind,
  /// focus:<id>.
  var actions: [(Int, String)] = []

  static func watts(_ script: [[Double]], at t: Double) -> Double {
    let w = script.last { $0[0] <= t }?[1] ?? 0
    return w > 0 ? max(0, w + 12 * sin(t * 0.9)) : 0
  }

  func input() -> [String: AnyEncodable] {
    var o = goldenObject([
      "route": routeID, "seed": String(seed), "kg": kg, "ftp": ftp, "startM": startM, "ridesYourWorkout": ridesYourWorkout,
      "seconds": seconds, "every": every, "script": script, "actions": actions.map { [AnyEncodable($0.0), AnyEncodable($0.1)] },
    ])
    if inlineRoute { o["routeData"] = AnyEncodable(SimJSON.route(route)) }
    if let partner { o["partner"] = AnyEncodable(goldenObject(["pace": partner.pace.rawValue, "wattsPerKg": partner.wattsPerKg])) }
    if let event {
      var e = goldenObject(["id": event.id, "kind": event.kind.rawValue, "name": event.name, "laps": event.laps,
                            "fieldSize": event.fieldSize, "routeID": event.routeID, "start": 0.0])
      if let band = event.band { e["band"] = AnyEncodable([band.lowerBound, band.upperBound]) }
      if let finish = event.finish { e["finish"] = AnyEncodable(finish.rawValue) }
      if let id = event.workoutID { e["workoutID"] = AnyEncodable(id) }
      o["event"] = AnyEncodable(e)
    }
    if let workout { o["workout"] = AnyEncodable([Double(workout.minutes), workout.intensity]) }
    return o
  }

  static func move(_ m: GroupRider.Move) -> [Double] {
    switch m {
    case .none: [0, 0]
    case .attack(let u): [1, u]
    case .sprint(let u): [2, u]
    case .breakaway(let u): [3, u]
    case .spent(let u): [4, u]
    }
  }

  static func target(_ t: WatchTarget) -> String {
    switch t {
    case .leader: "leader"
    case .nextToFinish: "next"
    case .rival: "rival"
    case .rider(let id): "rider:\(id)"
    }
  }

  static func watchJSON(_ status: RaceWatchStatus) -> [String: AnyEncodable] {
    goldenObject([
      "target": target(status.target), "riderID": status.riderID, "place": status.place, "metresToGo": status.metresToGo,
      "finished": status.finished, "racing": status.racing,
      "rows": status.rows.map { [Double($0.id), Double($0.place), $0.seconds ?? -1, $0.metresToGo, $0.isRival ? 1 : 0, $0.isWatched ? 1 : 0] },
    ])
  }

  func run() -> [String: AnyEncodable] {
    var group = event.map { GroupRide(event: $0, route: route, yourKg: kg, yourFTP: ftp, at: startM, seed: seed) }
      ?? GroupRide(seed: seed, yourKg: kg, yourFTP: ftp, at: startM, isLoop: route.isLoop, partner: partner)
    if event == nil { group.ridesYourWorkout = ridesYourWorkout }
    var segments = SegmentTimer()
    var watch: RaceWatch?
    var distance = startM, speed = 0.0
    var snapshots: [[String: AnyEncodable]] = [], taps: [[AnyEncodable]] = []
    for tick in 0..<(seconds * 20) {
      let t = Double(tick) / 20, power = Self.watts(script, at: t)
      var physics = RidePhysics(riderKg: kg)
      physics.roll(on: route.surface(at: distance))
      group.step(route: route, distance: distance, speed: speed, power: power, dt: 0.05)
      speed = group.towed(physics.advance(speed: speed, power: power, grade: route.smoothedGrade(at: distance), draft: group.you.draft, dt: 0.05))
      distance += speed * 0.05
      let riders = group.riders.filter(\.isOnRoad).map {
        SegmentTimer.Rider(id: $0.id, name: $0.name, distance: $0.isYou ? distance : $0.distance, power: $0.isYou ? power : $0.power)
      }
      segments.step(route: route, riders: riders, dt: 0.05)
      guard tick % 20 == 19 else { continue }
      let second = (tick + 1) / 20
      for (_, action) in actions.filter({ $0.0 == second }) {
        let parts = action.split(separator: ":").map(String.init)
        switch parts[0] {
        case "bottle": taps.append([AnyEncodable(second), AnyEncodable(group.takeBottle())])
        case "leave": group.leaveEvent()
        case "rival": group.toggleRival(Int(parts[1])!)
        case "partner": group.changePartner(to: PacePartner.partners(ftp: ftp, kg: kg).first { $0.pace.rawValue == parts[1] }!)
        case "rejoin": group.rejoin(at: distance, time: group.time)
        case "watch":
          let target: WatchTarget = parts[1] == "next" ? .nextToFinish : parts[1] == "rival" ? .rival : .leader
          if watch == nil { watch = RaceWatch(target, in: group) } else { watch?.follow(target, in: group) }
        case "step": watch?.step(ahead: parts[1] == "ahead", in: group)
        case "focus": group.focus(on: Int(parts[1]))
        default: break
        }
      }
      if watch == nil, group.run?.isRace == true, group.hasFinished(0) { watch = RaceWatch(.leader, in: group) }
      watch?.update(in: group)
      guard second % every == 0 else { continue }
      snapshots.append(goldenObject([
        "t": second, "time": group.time, "you": [distance, speed, power],
        "riders": group.riders.map { r in
          [Double(r.id), r.distance, r.lane, r.speed, r.power, r.draft, r.reserve, Double(r.rank)] + Self.move(r.move)
            + [r.isOnRoad ? 1 : 0, r.sitsUp ? 1 : 0, r.holdWattsPerKg ?? -1]
        },
        "standings": group.standings(), "partner": group.partnerStatus, "fence": group.fenceStatus, "catchUp": group.catchUpStatus,
        "race": group.racePosition(), "watch": watch.flatMap { $0.status(in: group) }.map(Self.watchJSON),
        "watchDone": watch.map { $0.isDone(in: group) }, "drawn": group.drawn.map(\.id),
        "live": segments.live(distance: distance).map { [$0.elapsed, $0.metresToGo, $0.fraction, Double($0.field.count)] },
      ]))
    }
    return goldenObject([
      "snapshots": snapshots, "taps": taps, "efforts": segments.efforts, "lines": group.run?.lines,
      "finish": group.run?.finishOrder.map { [Double($0), group.run?.finishTimes[$0] ?? 0] },
      "result": group.eventResult(eventID: event?.id ?? "free"), "rivalPicks": group.rivalPicks(),
      "leftAt": group.leftEventAt, "bottles": group.bottlesTaken,
    ])
  }
}
