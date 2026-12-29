import Foundation
import Testing
@testable import ZephyrKit

/// Every rider the ride poses stays on the paved road, faces along it and keeps clear of the others, measured against
/// the road as Zephyr World draws it (`RoadCurve` through each road's samples, three steps a sample).
struct RoadFollowingTests {
  init() { TestCatalog.load() }

  /// A bike's footprint: wheel to wheel, and bar end to bar end with the rider's elbows.
  static let footprintLength = Drafting.bikeLengthM
  static let footprintWidth = 0.5
  /// A rider's centre stays this far inside the paved edge: half the footprint plus a few centimetres.
  static let edgeMargin = 0.3
  /// The most a rider turns from the road's line: a lane change's steer, never more.
  static let maxSteer = 12.0 * .pi / 180

  /// The drawn centre lines of a route's roads, binned for nearest-segment lookups.
  struct DrawnRoads {
    struct Segment { let ax, ay, bx, by, halfWidth: Double }
    var cells: [Int64: [Segment]] = [:]
    static let cell = 25.0

    /// `steps` 3 is the mesh as drawn; finer, the smooth curve it's drawn from, for the road's direction.
    init(route: Route, steps: Int = 3, world: WorldMap = .aeolia) {
      for road in Set(route.traversals.map(\.road)).map({ world.roads[$0] }) {
        let line = RoadCurve.dense(road.samples, steps: steps)
        for i in 0..<(line.count - 1) {
          let a = line[i], b = line[i + 1]
          let along = Double(i) / Double(steps) * Route.spacing
          let s = Segment(ax: a.x, ay: a.y, bx: b.x, by: b.y, halfWidth: road.halfWidth(at: along))
          for key in Self.keys(minX: min(a.x, b.x), maxX: max(a.x, b.x), minY: min(a.y, b.y), maxY: max(a.y, b.y)) {
            cells[key, default: []].append(s)
          }
        }
      }
    }

    static func keys(minX: Double, maxX: Double, minY: Double, maxY: Double) -> [Int64] {
      var out: [Int64] = []
      for i in Int(floor(minX / cell))...Int(floor(maxX / cell)) {
        for j in Int(floor(minY / cell))...Int(floor(maxY / cell)) { out.append(Int64(i) << 32 | Int64(UInt32(bitPattern: Int32(j)))) }
      }
      return out
    }

    /// How far past the paved edge the point lies (negative: inside it), and how far `heading` turns from the line of
    /// the road under it (where roads meet, the one it turns least from).
    func edge(_ x: Double, _ y: Double, heading: Double) -> (beyond: Double, steer: Double) {
      var beyond = Double.infinity, nearestSteer = 0.0, onSteer = Double.infinity
      for key in Self.keys(minX: x - 6, maxX: x + 6, minY: y - 6, maxY: y + 6) {
        for s in cells[key] ?? [] {
          let dx = s.bx - s.ax, dy = s.by - s.ay, l2 = max(1e-9, dx * dx + dy * dy)
          let t = min(1, max(0, ((x - s.ax) * dx + (y - s.ay) * dy) / l2))
          let off = hypot(x - (s.ax + dx * t), y - (s.ay + dy * t)) - s.halfWidth
          let steer = RoadFollowingTests.steer(heading, road: atan2(dy, dx))
          if off < beyond { (beyond, nearestSteer) = (off, steer) }
          if off < 0.5 { onSteer = min(onSteer, steer) }
        }
      }
      return (beyond, onSteer.isFinite ? onSteer : nearestSteer)
    }
  }

  /// The angle between a rider's heading and the road's line, whichever way the road was drawn.
  static func steer(_ heading: Double, road: Double) -> Double {
    let d = abs(remainder(heading - road, .pi))
    return min(d, .pi - d)
  }

  /// The gap between two footprints along the axis that separates them best (negative: they overlap by that much).
  static func gap(_ a: RiderPose, _ b: RiderPose) -> Double {
    func corners(_ p: RiderPose) -> [(Double, Double)] {
      let fx = cos(p.heading), fy = sin(p.heading), l = footprintLength / 2, w = footprintWidth / 2
      return [(l, w), (l, -w), (-l, -w), (-l, w)].map { (p.x + fx * $0.0 - fy * $0.1, p.y + fy * $0.0 + fx * $0.1) }
    }
    let ca = corners(a), cb = corners(b)
    var best = -Double.infinity
    for h in [a.heading, a.heading + .pi / 2, b.heading, b.heading + .pi / 2] {
      let ax = cos(h), ay = sin(h)
      let pa = ca.map { $0.0 * ax + $0.1 * ay }, pb = cb.map { $0.0 * ax + $0.1 * ay }
      best = max(best, max(pb.min()! - pa.max()!, pa.min()! - pb.max()!))
    }
    return best
  }

  struct Worst: CustomStringConvertible {
    var offRoad = -Double.infinity, offWhere = ""
    var steer = 0.0, steerWhere = ""
    var gap = Double.infinity, gapWhere = ""
    var description: String {
      String(format: "centre %.2f m past the paved edge (%@), steer %.1f° (%@), gap %.2f m (%@)", offRoad,
             offWhere, steer * 180 / .pi, steerWhere, gap, gapWhere)
    }

    /// Round a turnaround riders turn about, so only the road's edge holds there.
    /// `centre` is the route's own line there, whose road the rider faces along.
    mutating func check(_ pose: RiderPose, centre: RoutePosition, roads: DrawnRoads, curve: DrawnRoads, turning: Bool = false,
                        at label: @autoclosure () -> String) {
      let edge = roads.edge(pose.x, pose.y, heading: pose.heading)
      if edge.beyond > offRoad { (offRoad, offWhere) = (edge.beyond, label()) }
      let along = curve.edge(centre.x, centre.y, heading: pose.heading).steer
      if !turning, along > steer { (steer, steerWhere) = (along, label()) }
    }
  }

  /// Round a turnaround, or across a junction's corner where one road's ribbon meets the next at an angle.
  static func turning(_ route: Route, _ d: Double) -> Bool {
    route.turnaroundsM.contains { abs(remainder(route.wrap(d) - $0, route.lengthM)) < 8 }
      || route.junctionsM.contains { abs(remainder(route.wrap(d) - $0, route.lengthM)) < 10 }
  }

  /// The route's tightest bends, as route metres: the sharpest turn over 20 m, at least 120 m apart.
  static func bends(_ route: Route, count: Int) -> [Double] {
    let turns = stride(from: 0.0, to: route.lengthM, by: 5).map { d in
      (d, abs(remainder(route.position(at: d + 10).heading - route.position(at: d - 10).heading, 2 * .pi)))
    }.sorted { $0.1 > $1.1 }
    var out: [Double] = []
    for (d, turn) in turns where turn > 0.5 && out.count < count && out.allSatisfy({ abs($0 - d) > 120 }) { out.append(d) }
    return out
  }

  /// Every place any rider can stand across the road, every metre of every route, at the edges of the lanes riders steer in.
  @Test func everyLaneRidersCanTakeStaysOnTheRoad() {
    var worst = Worst()
    for route in RouteLibrary.all {
      let roads = DrawnRoads(route: route), curve = DrawnRoads(route: route, steps: 12)
      for d in stride(from: 0.0, to: route.lengthM, by: 1) {
        let lanes = GroupRide.lanes(route: route, at: d)
        for lane in [lanes.lowerBound, lanes.upperBound, GroupRide.laneRange.lowerBound, GroupRide.laneRange.upperBound] {
          worst.check(route.riderPose(at: d, lane: lane), centre: route.position(at: d), roads: roads, curve: curve, turning: Self.turning(route, d),
                      at: "\(route.id) \(Int(d)) m lane \(lane)")
        }
      }
    }
    print("lanes: \(worst)")
    #expect(worst.offRoad <= -Self.edgeMargin, "\(worst)")
    #expect(worst.steer <= Self.maxSteer, "\(worst)")
  }

  /// The group ridden through each route's tightest bends: everyone on the road, facing along it, never touching.
  @Test func theGroupRidesTheTightBendsOnTheRoadAndApart() {
    var worst = Worst()
    let physics = RidePhysics(riderKg: 72)
    for route in RouteLibrary.all {
      let roads = DrawnRoads(route: route), curve = DrawnRoads(route: route, steps: 12)
      for bend in Self.bends(route, count: 4) {
        var group = GroupRide(seed: 7, yourKg: 72, yourFTP: 260, at: bend - 150, isLoop: route.isLoop)
        var distance = bend - 150, speed = 8.0
        let dt = 0.05
        for tick in 0..<Int(50 / dt) {
          let grade = route.smoothedGrade(at: distance)
          group.step(route: route, distance: distance, speed: speed, power: 220, dt: dt)
          speed = physics.advance(speed: speed, power: 220, grade: grade, draft: group.you.draft, dt: dt)
          distance += speed * dt
          let riders = group.riders.filter(\.isOnRoad)
          let poses = riders.map { route.riderPose(at: $0.distance, lane: $0.lane, laneSpeed: $0.laneSpeed, speed: $0.speed) }
          for (rider, pose) in zip(riders, poses) where abs(rider.distance - bend) < 60 {
            worst.check(pose, centre: route.position(at: rider.distance), roads: roads, curve: curve, turning: Self.turning(route, rider.distance), at: "\(route.id) bend \(Int(bend)) rider \(rider.id) at \(Int(rider.distance))")
          }
          for i in poses.indices where abs(riders[i].distance - bend) < 60 {
            for j in poses.indices where j > i && abs(riders[j].distance - riders[i].distance) < 4 {
              let g = Self.gap(poses[i], poses[j])
              if g < worst.gap {
                let a = riders[i], b = riders[j]
                (worst.gap, worst.gapWhere) = (g, String(format: "%@ bend %d riders %d/%d at %.1f/%.1f lanes %.2f/%.2f t %d", route.id, Int(bend), a.id, b.id, a.distance, b.distance, a.lane, b.lane, tick))
              }
            }
          }
        }
      }
    }
    print("group: \(worst)")
    #expect(worst.offRoad <= -Self.edgeMargin, "\(worst)")
    #expect(worst.steer <= Self.maxSteer, "\(worst)")
    #expect(worst.gap > 0, "\(worst)")
  }

  /// A group as a still poses it at each tight bend, before it has ridden: on the road and apart.
  @Test func aStillGroupStandsOnTheRoadAndApart() {
    var worst = Worst()
    for route in RouteLibrary.all {
      let roads = DrawnRoads(route: route), curve = DrawnRoads(route: route, steps: 12)
      for bend in Self.bends(route, count: 4) {
        for offset in stride(from: -30.0, through: 10, by: 5) {
          var group = GroupRide(yourKg: 72, yourFTP: 250, at: bend + offset, isLoop: route.isLoop)
          group.settle(on: route)
          let riders = group.riders.filter(\.isOnRoad)
          let poses = riders.map { route.riderPose(at: $0.distance, lane: $0.lane) }
          for (rider, pose) in zip(riders, poses) {
            worst.check(pose, centre: route.position(at: rider.distance), roads: roads, curve: curve,
                        turning: Self.turning(route, rider.distance), at: "\(route.id) still \(Int(bend + offset)) rider \(rider.id)")
          }
          for i in poses.indices {
            for j in poses.indices where j > i && abs(riders[j].distance - riders[i].distance) < 4 {
              let g = Self.gap(poses[i], poses[j])
              if g < worst.gap { (worst.gap, worst.gapWhere) = (g, "\(route.id) still \(Int(bend + offset)) riders \(riders[i].id)/\(riders[j].id)") }
            }
          }
        }
      }
    }
    print("still: \(worst)")
    #expect(worst.offRoad <= -Self.edgeMargin, "\(worst)")
    #expect(worst.steer <= Self.maxSteer, "\(worst)")
    #expect(worst.gap > 0, "\(worst)")
  }
}
