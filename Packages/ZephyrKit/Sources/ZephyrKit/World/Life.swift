import Foundation

/// Someone or something that makes Aeolia feel lived in: fans along the segment finishes and the Alpe's hairpins,
/// people in the town squares, flags and bunting, sailing boats offshore, cows, sheep and horses in the fields.
nonisolated public struct LifeSpot: Hashable, Sendable {
  public enum Kind: String, Sendable, CaseIterable {
    case fan, cow, sheep, sailboat, flag, bunting, horse
  }

  /// A fan's gesture, chosen once: renderers animate it. `shoulders` is a parent with a child up on their shoulders;
  /// `run` waits at a summit to run alongside the rider on the verge.
  public enum Pose: Int, Sendable, CaseIterable {
    case clap, wave, cheer, flag, crossed, film, shout, shoulders, run
  }

  /// The build that carries a child on its shoulders and the one that runs alongside.
  public static let parentVariant = 0
  public static let runnerVariant = 3
  /// The child's build: never posed beyond clapping, cheering and waving.
  public static let childVariant = 5

  public let kind: Kind
  public let x: Double
  public let y: Double
  /// Radians counter-clockwise from east: the way it faces (a fan toward the road, bunting along it).
  public let heading: Double
  /// Which of the renderer's models (people, flag colours); an animal's breed, plus `lyingVariant` lying down.
  public var variant = 0
  public static let lyingVariant = 4
  public var isLying: Bool { [.cow, .sheep, .horse].contains(kind) && variant >= Self.lyingVariant }
  public var pose = Pose.clap
  /// Bunting: the width it spans across the street, metres.
  public var spanM = 0.0
  /// Fans: how loud the crowd sounds here (`Soundscape.crowd`), 0 to 1; 0 away from a segment's line.
  public var crowd = 0.0
}

/// Where Aeolia's life goes. Fans stand only where `Soundscape` plays the crowd, so the crowd heard is the crowd seen.
public enum WorldLife {
  /// Everything but the animals, placed once.
  public static var aeolia: [LifeSpot] { memo.value(for: .aeolia, build: LifeLayout.place(on:)) }
  private static let memo = WorldMemo<[LifeSpot]>()

  /// What stands in a square of ground, `size` metres from (`minX`, `minY`); animals only where `animals`.
  public static func spots(minX: Double, minY: Double, size: Double, map: WorldMap = .aeolia, animals: Bool) -> [LifeSpot] {
    let fixed = (map.roads.count == WorldMap.aeolia.roads.count ? aeolia : LifeLayout.place(on: map)).filter {
      $0.x >= minX && $0.x < minX + size && $0.y >= minY && $0.y < minY + size
    }
    return animals ? fixed + LifeLayout.animals(minX: minX, minY: minY, size: size, map: map) : fixed
  }

  /// How far a summit's runners run alongside the rider before they stop.
  public static let runM = 40.0
  /// Where each of the Alpe's hairpin crowds and the Koppenberg's steep crowd gathers, so `Soundscape` plays them
  /// like the crowds at the lines.
  public static let hairpinCrowds = LifeLayout.hairpinKnots(on: .aeolia).map(\.centre)
    + LifeLayout.steepKnots(on: .aeolia).map { (x: $0.centre.x, y: $0.centre.y) }
  /// A hairpin crowd sounds full within `nearM` of its knot and fades out by `farM`.
  public static let nearM = 25.0
  public static let farM = 110.0

  /// Town squares with people in them (every town's but a hamlet's), where their chatter plays: full within `squareNearM`
  /// of the square, where its knots of people stand, fading out by `squareFarM`.
  public static let squares: [(x: Double, y: Double)] = Town.aeolia.filter { $0.kind != .hamlet }
    .compactMap { WorldMap.aeolia.junction($0.junction) }.map { (x: $0.x, y: $0.y) }
  public static let squareNearM = 70.0
  public static let squareFarM = 160.0

  /// 0–1: how close (`x`, `y`) is to a town square with people.
  public static func townSquare(x: Double, y: Double) -> Double {
    let nearest = squares.map { hypot($0.x - x, $0.y - y) }.min() ?? .infinity
    return min(1, max(0, (squareFarM - nearest) / (squareFarM - squareNearM)))
  }

  /// 0–1: how loud the hairpin crowds sound at (`x`, `y`).
  public static func hairpinCrowd(x: Double, y: Double) -> Double {
    let nearest = hairpinCrowds.map { hypot($0.x - x, $0.y - y) }.min() ?? .infinity
    return min(1, max(0, (farM - nearest) / (farM - nearM)))
  }
}

enum LifeLayout {
  /// Fans stand in rows this far past the road's edge, a step apart.
  static let rowsM = [0.7, 1.5, 2.3]
  /// Along the road, a front-row fan per this many metres where the crowd is loudest.
  static let spacingM = 1.5
  /// No two people closer than this, centre to centre: a body's width with room for a clap or a cheer.
  static let gapM = 0.8

  static func place(on map: WorldMap) -> [LifeSpot] {
    let runners = map.segments.filter { $0.kind == .climb }.flatMap { runners(for: $0, on: map) }
    let crowds = map.segments.filter { $0.kind != .sector }.flatMap { fans(for: $0, on: map).map(\.spot) }
      + hairpinFans(on: map) + steepFans(on: map) + towns(on: map)
    return spaced(crowds, clearOf: runners) + archFlags(on: map) + sailboats(on: map) + runners
  }

  /// The people kept at least `gapM` apart, first come first kept, and none on a runner's line, so no two are drawn
  /// through each other where crowds, rows and knots overlap.
  static func spaced(_ people: [LifeSpot], clearOf runners: [LifeSpot]) -> [LifeSpot] {
    var cells: [SIMD2<Int>: [(x: Double, y: Double)]] = [:]
    func cell(_ x: Double, _ y: Double) -> SIMD2<Int> { SIMD2(Int(floor(x / gapM)), Int(floor(y / gapM))) }
    func free(_ x: Double, _ y: Double) -> Bool {
      let c = cell(x, y)
      for dx in -1...1 {
        for dy in -1...1 where cells[c &+ SIMD2(dx, dy)]?.contains(where: { hypot($0.x - x, $0.y - y) < gapM }) ?? false {
          return false
        }
      }
      return true
    }
    func take(_ x: Double, _ y: Double) { cells[cell(x, y), default: []].append((x, y)) }
    func inWay(_ x: Double, _ y: Double) -> Bool {
      runners.contains { r in
        let along = min(WorldLife.runM, max(0, (x - r.x) * cos(r.heading) + (y - r.y) * sin(r.heading)))
        return hypot(x - r.x - cos(r.heading) * along, y - r.y - sin(r.heading) * along) < gapM
      }
    }
    return people.filter { person in
      guard free(person.x, person.y), !inWay(person.x, person.y) else { return false }
      take(person.x, person.y)
      return true
    }
  }

  /// A point on a road `metres` from its `from` end, and its heading that way.
  static func point(_ road: Road, _ metres: Double) -> (x: Double, y: Double, heading: Double) {
    let m = min(road.lengthM, max(0, metres))
    let i = min(road.samples.count - 2, max(0, Int(m / Route.spacing))), t = m / Route.spacing - Double(i)
    let a = road.samples[i], b = road.samples[i + 1]
    return (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, atan2(b.y - a.y, b.x - a.x))
  }

  /// `offset` metres right of a road (negative: left), facing back toward it.
  static func beside(_ road: Road, _ metres: Double, offset: Double) -> (x: Double, y: Double, facing: Double) {
    let p = point(road, metres)
    return (p.x + sin(p.heading) * offset, p.y - cos(p.heading) * offset, p.heading + (offset > 0 ? .pi / 2 : -.pi / 2))
  }

  /// Clear of every other road and off any bridge: the nearest road is this one, and the spot isn't on it.
  static func clear(_ x: Double, _ y: Double, of road: Road, on map: WorldMap) -> Bool {
    guard let hit = map.nearestRoad(x: x, y: y) else { return false }
    return hit.road == road.id && !hit.bridge && hit.distanceM > hit.halfWidth + 0.4
  }

  static func random(_ parts: Int...) -> SeededRandom {
    SeededRandom(seed: parts.reduce(UInt64(0x11FE)) { ($0 &* 0x100_0000_01B3) ^ UInt64(bitPattern: Int64($1)) })
  }

  /// A fan's gesture: mostly clapping, cheering and waving, some with a flag, arms crossed, filming on a phone or
  /// shouting through cupped hands, now and then a child on a parent's shoulders (who then takes the parent's build).
  static func pose(_ rng: inout SeededRandom, crowd: Double, child: Bool) -> LifeSpot.Pose {
    let roll = Double.random(in: 0..<1, using: &rng)
    if !child, roll < 0.1 + 0.1 * crowd { return .flag }
    if roll < 0.36 { return .clap }
    if roll < 0.56 { return .cheer }
    if roll < 0.68 || child { return .wave }
    if roll < 0.78 { return .crossed }
    if roll < 0.88 { return .film }
    return roll < 0.97 ? .shout : .shoulders
  }

  /// A fan of a random build with its gesture, the parent's build when it carries a child.
  static func fan(_ x: Double, _ y: Double, facing: Double, crowd: Double, _ rng: inout SeededRandom) -> LifeSpot {
    var fan = LifeSpot(kind: .fan, x: x, y: y, heading: facing)
    fan.variant = Int.random(in: 0..<8, using: &rng)
    fan.pose = pose(&rng, crowd: crowd, child: fan.variant == LifeSpot.childVariant)
    if fan.pose == .shoulders { fan.variant = LifeSpot.parentVariant }
    fan.crowd = crowd
    return fan
  }

  /// A runner each side near a climb's top, in the front row where the verge runs straight for `WorldLife.runM`
  /// up the road, facing up it: renderers run them along that line beside the rider, never into the road.
  static func runners(for segment: Segment, on map: WorldMap) -> [LifeSpot] {
    let road = map.roads[segment.road], way = segment.forward ? 1.0 : -1.0
    return [1.0, -1.0].compactMap { side in
      for before in stride(from: 160.0, through: WorldLife.runM + 10, by: -10) {
        let metres = segment.endM - before * way
        guard metres > 0, metres < road.lengthM else { continue }
        let at = beside(road, metres, offset: side * (road.halfWidth(at: metres) + rowsM[0]))
        let heading = point(road, metres).heading + (way > 0 ? 0 : .pi)
        guard runway(at.x, at.y, heading: heading, of: road, on: map) else { continue }
        var runner = LifeSpot(kind: .fan, x: at.x, y: at.y, heading: heading)
        runner.variant = LifeSpot.runnerVariant
        runner.pose = .run
        runner.crowd = 1 - before / Soundscape.leadM
        return runner
      }
      return nil
    }
  }

  /// Whether the line `WorldLife.runM` ahead of a spot stays on the verge beside its road the whole way.
  static func runway(_ x: Double, _ y: Double, heading: Double, of road: Road, on map: WorldMap) -> Bool {
    stride(from: 0.0, through: WorldLife.runM, by: 4).allSatisfy { step in
      let px = x + cos(heading) * step, py = y + sin(heading) * step
      guard let hit = map.nearestRoad(x: px, y: py), clear(px, py, of: road, on: map) else { return false }
      return hit.distanceM > hit.halfWidth + 0.3 && hit.distanceM < hit.halfWidth + 1.6
    }
  }

  /// The crowd at a climb or sprint's line: from `Soundscape.leadM` before it to `trailM` past, thickest at the line,
  /// thinning as the sound does, on both sides of the road.
  static func fans(for segment: Segment, on map: WorldMap) -> [(spot: LifeSpot, metres: Double)] {
    let road = map.roads[segment.road], way = segment.forward ? 1.0 : -1.0
    var rng = random(segment.road, Int(segment.endM), 7)
    var out: [(LifeSpot, Double)] = []
    var before = Soundscape.leadM
    while before > -Soundscape.trailM {
      let crowd = before >= 0 ? 1 - before / Soundscape.leadM : 1 + before / Soundscape.trailM
      before -= spacingM / max(0.25, crowd)
      let metres = segment.endM - before * way
      guard metres > 0, metres < road.lengthM, crowd > 0.05 else { continue }
      let hw = road.halfWidth(at: metres)
      for side in [1.0, -1.0] {
        for (row, step) in rowsM.enumerated() where Double(row) < crowd * 3 {
          guard Double.random(in: 0..<1, using: &rng) < 0.4 + 0.6 * crowd else { continue }
          let jitter = Double.random(in: -0.6...0.6, using: &rng) * way
          let at = beside(road, metres + jitter, offset: side * (hw + step + Double.random(in: -0.15...0.15, using: &rng)))
          guard clear(at.x, at.y, of: road, on: map) else { continue }
          let facing = at.facing + Double.random(in: -0.4...0.4, using: &rng)
          out.append((fan(at.x, at.y, facing: facing, crowd: crowd, &rng), metres + jitter))
        }
      }
    }
    return out
  }

  /// The Alpe d'Huez's road and its hairpins: each bend's metres, the side outside it and where its knot gathers.
  static func hairpinKnots(on map: WorldMap) -> [(road: Road, metres: Double, outside: Double, centre: (x: Double, y: Double))] {
    guard let island = map.islands.first(where: { $0.id == "alpe-dhuez" }),
          let road = map.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction }) else { return [] }
    return hairpins(road).map { metres in
      let before = point(road, metres - 25), after = point(road, metres + 25)
      // The outside of a left-hand bend is on the right.
      let outside = remainder(after.heading - before.heading, 2 * .pi) > 0 ? 1.0 : -1.0
      let at = beside(road, metres, offset: outside * (road.halfWidth(at: metres) + rowsM[1]))
      return (road, metres, outside, (at.x, at.y))
    }
  }

  /// The Alpe d'Huez's hairpins, each with its knot of fans on the outside of the bend.
  static func hairpinFans(on map: WorldMap) -> [LifeSpot] {
    var out: [LifeSpot] = []
    for (k, knot) in hairpinKnots(on: map).enumerated() {
      var rng = random(knot.road.id, k, 21)
      for _ in 0..<26 {
        let along = knot.metres + Double.random(in: -22...22, using: &rng)
        let hw = knot.road.halfWidth(at: along)
        let at = beside(knot.road, along, offset: knot.outside * (hw + rowsM.randomElement(using: &rng)!))
        guard clear(at.x, at.y, of: knot.road, on: map) else { continue }
        let facing = at.facing + Double.random(in: -0.5...0.5, using: &rng)
        var knot = fan(at.x, at.y, facing: facing, crowd: 0.6, &rng)
        knot.crowd = 0
        out.append(knot)
      }
    }
    return out
  }

  /// The Koppenberg's steepest 180 m of cobbles, a knot of fans every 30 m up it.
  static func steepKnots(on map: WorldMap) -> [(road: Road, metres: Double, centre: (x: Double, y: Double))] {
    guard let segment = map.segments.first(where: { $0.id == "koppenberg" }), segment.forward else { return [] }
    let road = map.roads[segment.road], window = 180.0
    let starts = stride(from: segment.startM, through: segment.endM - window, by: 10)
    guard let steepest = starts.max(by: {
      road.elevation(at: $0 + window) - road.elevation(at: $0) < road.elevation(at: $1 + window) - road.elevation(at: $1)
    }) else { return [] }
    return stride(from: steepest + 15, to: steepest + window, by: 30).map { metres in
      let p = point(road, metres)
      return (road, metres, (p.x, p.y))
    }
  }

  /// Both verges of the Koppenberg's steepest stretch packed with fans, as its cobbles are on race day.
  static func steepFans(on map: WorldMap) -> [LifeSpot] {
    var out: [LifeSpot] = []
    for (k, knot) in steepKnots(on: map).enumerated() {
      var rng = random(knot.road.id, k, 33)
      for _ in 0..<34 {
        let along = knot.metres + Double.random(in: -15...15, using: &rng), side = Bool.random(using: &rng) ? 1.0 : -1.0
        let at = beside(knot.road, along, offset: side * (knot.road.halfWidth(at: along) + rowsM.randomElement(using: &rng)!))
        guard clear(at.x, at.y, of: knot.road, on: map) else { continue }
        var fan = fan(at.x, at.y, facing: at.facing + Double.random(in: -0.5...0.5, using: &rng), crowd: 0.8, &rng)
        fan.crowd = 0
        out.append(fan)
      }
    }
    return out
  }

  /// Bends that turn the road round, by metres: where the heading swings more than 120 degrees within 60 m.
  static func hairpins(_ road: Road) -> [Double] {
    var out: [Double] = []
    var metres = 30.0
    while metres < road.lengthM - 30 {
      let swing = abs(remainder(point(road, metres + 30).heading - point(road, metres - 30).heading, 2 * .pi))
      if swing > 2.1, out.last.map({ metres - $0 > 120 }) ?? true {
        out.append(metres)
        metres += 60
      }
      metres += 5
    }
    return out
  }

  /// Each town's people on the pavements round its junction, flags at the corner and bunting across its streets.
  static func towns(on map: WorldMap) -> [LifeSpot] {
    var out: [LifeSpot] = []
    for town in Town.aeolia where town.kind != .hamlet {
      for road in map.roads where road.from == town.junction || road.to == town.junction {
        let fromHere = road.from == town.junction
        let along = { (m: Double) in fromHere ? m : road.lengthM - m }
        var rng = random(road.id, fromHere ? 1 : 2, 33)
        for metres in stride(from: 30.0, through: town.coreM - 20, by: 30) where metres < road.lengthM / 2 {
          let at = along(metres)
          guard !road.isBridge(at: at) else { continue }
          let p = point(road, at)
          var bunting = LifeSpot(kind: .bunting, x: p.x, y: p.y, heading: p.heading)
          bunting.spanM = road.halfWidth(at: at) + 2.9
          bunting.variant = Int.random(in: 0..<3, using: &rng)
          out.append(bunting)
        }
        // A knot of people chatting on each side of the street, a few metres out.
        for side in [1.0, -1.0] {
          let centre = along(Double.random(in: 18...min(60, max(20, town.coreM - 10)), using: &rng))
          for _ in 0..<Int.random(in: 2...5, using: &rng) {
            let hw = road.halfWidth(at: centre)
            let at = beside(road, centre + Double.random(in: -2.5...2.5, using: &rng),
                            offset: side * (hw + Double.random(in: 0.9...2.2, using: &rng)))
            guard clear(at.x, at.y, of: road, on: map) else { continue }
            var person = LifeSpot(kind: .fan, x: at.x, y: at.y, heading: Double.random(in: 0..<(2 * .pi), using: &rng))
            person.variant = Int.random(in: 0..<8, using: &rng)
            person.pose = Double.random(in: 0..<1, using: &rng) < 0.5 ? .wave : .clap
            out.append(person)
          }
        }
        if town.kind != .village, fromHere {
          for k in 0..<3 {
            let at = beside(road, 12 + Double(k) * 4, offset: road.halfWidth(at: 12) + 2.4)
            guard clear(at.x, at.y, of: road, on: map) else { continue }
            var flag = LifeSpot(kind: .flag, x: at.x, y: at.y, heading: at.facing)
            flag.variant = 2 + (k + road.id) % 4
            out.append(flag)
          }
        }
      }
    }
    return out
  }

  /// Flags beside every sprint and climb arch, both sides: green at sprints, red and white at climbs.
  static func archFlags(on map: WorldMap) -> [LifeSpot] {
    Landmark.aeolia.filter { $0.kind == .sprintBanner || $0.kind == .climbBanner }.flatMap { arch -> [LifeSpot] in
      [-1.0, 1.0].flatMap { side in
        [2.2, 5.0].map { out in
          let offset = side * (arch.spanM + out)
          var flag = LifeSpot(kind: .flag, x: arch.x + sin(arch.heading) * offset, y: arch.y - cos(arch.heading) * offset,
                              heading: arch.heading)
          flag.variant = arch.kind == .sprintBanner ? 0 : 1
          return flag
        }
      }
    }
  }

  /// A few yachts out from each harbour, on open water well clear of the shore.
  static func sailboats(on map: WorldMap) -> [LifeSpot] {
    var out: [LifeSpot] = []
    for town in Town.aeolia where town.kind == .harbour {
      guard let j = map.junction(town.junction) else { continue }
      var rng = random(Int(j.x), Int(j.y), 44)
      var placed = 0
      for _ in 0..<80 where placed < 3 {
        let angle = Double.random(in: 0..<(2 * .pi), using: &rng), r = Double.random(in: 500...2200, using: &rng)
        let x = j.x + cos(angle) * r, y = j.y + sin(angle) * r, heading = Double.random(in: 0..<(2 * .pi), using: &rng)
        let centre = sailingCentre(x, y, heading: heading)
        guard openWater(centre.x, centre.y, map: map) else { continue }
        var boat = LifeSpot(kind: .sailboat, x: x, y: y, heading: heading)
        boat.variant = placed
        out.append(boat)
        placed += 1
      }
    }
    return out
  }

  /// Zephyr World sails a yacht from its spot, along its heading, round a circle this wide on its left (counter-clockwise).
  static let sailingRadiusM = 160.0

  static func sailingCentre(_ x: Double, _ y: Double, heading: Double) -> (x: Double, y: Double) {
    (x - sin(heading) * sailingRadiusM, y + cos(heading) * sailingRadiusM)
  }

  /// Sea at least 4 m deep all round the circle a yacht sails and a little beyond, no road (bridge or causeway) near.
  static func openWater(_ x: Double, _ y: Double, map: WorldMap) -> Bool {
    let reach = sailingRadiusM + 40
    for k in 0...8 {
      let r = k == 0 ? 0 : reach, a = Double(k) * .pi / 4
      if map.terrain(x: x + cos(a) * r, y: y + sin(a) * r) > -4 { return false }
    }
    return (map.nearestRoad(x: x, y: y)?.distanceM ?? 999) > reach + 60
  }
}
