// Ride/World/RoadEdges.swift
// Zephyr
//
// What lines each class of road (ZephyrKit's RoadClass): parapets or wooden barriers on a pass's drop side, rock above
// it and snow poles up high; a low wall on a coast road's sea side; hedgerows and dry-stone walls along the lanes.

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    /// Along +x: a stone parapet block, a wooden barrier bay, a low coast wall, a low stone parapet (grey granite), and the
    /// same in white limestone (Zephyr World tells them apart by variant).
    static let parapets: [SceneryMeshes] = [stoneParapet(), woodenBarrier(), coastWall(), lowParapet(), lowParapet()]
    static let snowPole = makeSnowPole()

    /// 3 m of mortared stone with a capping course, a touch longer than the 3 m spacing so bends leave no gap.
    private static func stoneParapet() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.rock.append(.box([0, 0.2, 0], size: [3.08, 1.0, 0.45]))
        out.wall.append(.box([0, 0.74, 0], size: [3.12, 0.09, 0.55]))
        return out
    }

    /// 3 m of knee-high dry stone with a flat capping, as lines the Stelvio's bends and the Ventoux's summit road.
    private static func lowParapet() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.rock.append(.box([0, 0.05, 0], size: [3.08, 0.6, 0.5]))
        out.rock.append(.box([0, 0.4, 0], size: [3.12, 0.1, 0.56]))
        return out
    }

    /// A 3 m bay of timber guard rail: a post at one end, a half-log rail and a lower board.
    private static func woodenBarrier() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.trunk.append(.box([-1.4, 0.2, 0], size: [0.16, 1.2, 0.16]))
        out.trunk.append(.loft([[-1.5, 0.68, 0], [1.5, 0.68, 0]], radii: [[0.11, 0.11], [0.11, 0.11]], sides: 6))
        out.trunk.append(.box([0, 0.36, 0.02], size: [3.0, 0.18, 0.06]))
        return out
    }

    /// 3 m of low sea wall, its top rounded off and whitewashed.
    private static func coastWall() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.rock.append(.box([0, 0.05, 0], size: [3.0, 0.9, 0.5]))
        out.wall.append(.box([0, 0.55, 0], size: [3.02, 0.12, 0.58]))
        return out
    }

    /// A snow pole: 2.6 m of post banded red and white so ploughs find the road's edge.
    private static func makeSnowPole() -> SceneryMeshes {
        var out = SceneryMeshes()
        for band in 0..<6 {
            let piece = WorldMesh.box([0, Float(band) * 0.42 + 0.21, 0], size: [0.07, 0.42, 0.07])
            if band % 2 == 0 { out.paint.append(piece) } else { out.climbPaint.append(piece) }
        }
        return out
    }

    /// Edges along every road in the tile, by its class.
    static func roadEdges(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for road in map.roads where road.roadClass != .boulevard && road.roadClass != .country {
            let island = map.islands.first { road.from == $0.footJunction || road.to == $0.topJunction }
            switch road.roadClass {
            case .pass: passEdges(road, island: island, key: key, map: map, into: &out)
            case .coast: coastEdges(road, key: key, map: map, into: &out)
            case .lane: laneEdges(road, flemish: island != nil, key: key, map: map, into: &out)
            default: break
            }
        }
    }

    private struct Edge {
        let x: Double, y: Double, elevation: Double, heading: Double
        let right: (x: Double, y: Double)
        func at(_ offset: Double, side: Double) -> (x: Double, y: Double) {
            (x + right.x * offset * side, y + right.y * offset * side)
        }
    }

    /// Points along a road every `step` metres inside the tile, clear of junctions, bridges and paved village streets.
    private static func edges(_ road: Road, step: Double, key: TileKey, map: WorldMap) -> [(metres: Double, edge: Edge)] {
        let inside = road.samples.indices.filter { i in
            let s = road.samples[i]
            return s.x >= key.minX - 20 && s.x < key.minX + key.size + 20 && s.y >= key.minY - 20 && s.y < key.minY + key.size + 20
        }
        guard let first = inside.first, let last = inside.last else { return [] }
        let start = max(30, (Double(first) * Route.spacing / step).rounded(.down) * step)
        return stride(from: start, to: min(road.lengthM - 30, Double(last + 1) * Route.spacing), by: step).compactMap { metres in
            let p = point(on: road, at: metres)
            guard p.x >= key.minX, p.x < key.minX + key.size, p.y >= key.minY, p.y < key.minY + key.size, !road.isBridge(at: metres),
                  RoadProfile.drawnClass(road, at: metres) == road.roadClass,
                  !map.junctions.contains(where: { hypot($0.x - p.x, $0.y - p.y) < 30 }) else { return nil }
            return (metres, Edge(x: p.x, y: p.y, elevation: p.elevation, heading: p.heading, right: (sin(p.heading), -cos(p.heading))))
        }
    }

    // swiftlint:disable:next function_parameter_count
    private static func put(_ kind: SceneryKind, variant: Int = 0, _ model: SceneryMeshes, _ e: Edge, offset: Double, side: Double,
                            drop: Double = 0.1, into out: inout SceneryMeshes) {
        let p = e.at(offset, side: side)
        out.place(kind, variant: variant, model, transform: place(p.x, p.y, e.elevation - drop, turn: Float(e.heading), scale: 1))
    }

    private static func passEdges(_ road: Road, island: ClimbIsland?, key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let hw = road.halfWidth, shift = island?.elevationShift ?? 0
        // Snow poles where the snow lies: the col's upper slopes, the classic passes above 1500 m.
        let snowLine = island == nil ? 600.0 : 1500.0
        // Each hairpin's platform is walled round its outside, whichever way the slope falls.
        let bends = road.hairpins.map { (metres: Double($0.index) * Route.spacing, outside: $0.turn) }
        let covered = galleryCache.flatMap { $0.road.id == road.id ? $0.start - 10...$0.end + 10 : nil }
        // The classic climbs' own: knee-high dry stone on the Stelvio, the Ventoux's summit road walled both sides.
        let stone = island?.id == "stelvio-prato" ? 3 : 0
        let summitWall = island?.id == "ventoux-bedoin" ? road.lengthM - 650 : .infinity
        for (metres, e) in edges(road, step: 3, key: key, map: map) where !(covered?.contains(metres) ?? false) {
            let tick = Int(metres / 3)
            let hairpin = bends.first { abs($0.metres - metres) < 35 }
            for side in [1.0, -1.0] {
                if metres > summitWall || hairpin?.outside == side {
                    let v = metres > summitWall ? 4 : stone
                    put(.parapet, variant: v, parapets[v], e,
                        offset: hw + 0.55, side: side, into: &out)
                    continue
                }
                // The ground is levelled to the road for 10–15 m; past that the mountainside falls away or rises.
                let near = e.at(hw + 22, side: side), far = e.at(hw + 35, side: side)
                let drop = e.elevation - max(map.height(x: near.x, y: near.y), map.height(x: far.x, y: far.y) + 3)
                let rise = map.height(x: near.x, y: near.y) - e.elevation
                if drop > 2.5 {
                    // Stone up high and on the classic climbs, timber rails lower down in the woods.
                    let masonry = island != nil || e.elevation > 450
                    if masonry || tick % 2 == 0 {
                        let v = masonry ? stone : 1
                        put(.parapet, variant: v, parapets[v], e, offset: hw + 0.55, side: side, into: &out)
                    }
                } else if rise > 3, tick % 4 == (side > 0 ? 0 : 2) {
                    // The cut above the road: rock breaking through the slope, its whole spread clear of the tarmac.
                    let v = tick % rocks.count, scale = 1.2 + Float(tick % 5) * 0.15
                    let p = e.at(hw + 1.0 + rockSpreadM(v) * Double(scale) + Double(tick % 3) * 0.7, side: side)
                    out.place(.rock, variant: v, rocks[v],
                              transform: place(p.x, p.y, map.height(x: p.x, y: p.y) - 0.6, turn: Float(metres), scale: scale))
                }
                if e.elevation - shift > snowLine, tick % 8 == 0 {
                    put(.snowPole, snowPole, e, offset: hw + 0.9, side: side, into: &out)
                }
            }
        }
    }

    private static func coastEdges(_ road: Road, key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let hw = road.halfWidth
        for (_, e) in edges(road, step: 3, key: key, map: map) {
            // The sea side: the coast roads run a couple of hundred metres in from the shore, the land falling to it.
            let right = e.at(hw + 150, side: 1), left = e.at(hw + 150, side: -1)
            let low = (right: map.height(x: right.x, y: right.y), left: map.height(x: left.x, y: left.y))
            let side = low.right < low.left ? 1.0 : -1.0
            guard min(low.right, low.left) < e.elevation - 3 else { continue }
            put(.parapet, variant: 2, parapets[2], e, offset: hw + 0.6, side: side, into: &out)
        }
    }

    /// Lanes run between hedgerows, dry-stone walls or open verges, a few hundred metres of each, side by side; a
    /// Flemish climb's between hedges and open fields only. The inside of a bend keeps a clear verge, so the chase
    /// camera looking across it sees the road rather than a wall of bushes.
    private static func laneEdges(_ road: Road, flemish: Bool, key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let hw = road.halfWidth
        for (metres, e) in edges(road, step: 2.5, key: key, map: map) where !inTownCore(x: e.x, y: e.y) {
            let tick = Int(metres / 2.5)
            for side in [1.0, -1.0] {
                let block = Int(metres / 220) &* 31 &+ road.id &* 7 &+ (side > 0 ? 0 : 3)
                let inside = insideTurn(road, at: metres, side: side)
                guard inside < bendClearTurn else { continue }
                let p = e.at(hw + 1.9 + 4 * smoothstep(bendClearTurn * 0.4, bendClearTurn, inside), side: side)
                guard abs(map.height(x: p.x, y: p.y) - e.elevation) < 1.5 else { continue }
                switch flemish && block % 5 == 3 ? 0 : block % 5 {
                case 0, 1, 2:
                    // Where the lane bends hard, a shrub set from one stretch can stand inside the next one's bend.
                    if inside > bendClearTurn * 0.3, insideBend(road, near: metres, x: p.x, y: p.y) { continue }
                    // Nor on the inside of another lane's bend where two run close.
                    if let hit = map.nearestRoad(x: p.x, y: p.y), hit.road != road.id, insideBend(hit, x: p.x, y: p.y, map: map) { continue }
                    let v = (tick &+ block) % shrubs.count
                    out.place(.shrub, variant: v, key.level > 0 ? shrubFar : shrubs[v],
                              transform: place(p.x, p.y, map.height(x: p.x, y: p.y) - 0.3, turn: Float(tick) * 1.7,
                                               scale: 0.55 + Float((tick &* 13) % 5) * 0.05))
                case 3 where tick % 4 == 0:
                    put(.stoneWall, stoneWall, e, offset: hw + 1.0, side: side, drop: e.elevation - map.height(x: p.x, y: p.y) + 0.05,
                        into: &out)
                default: break
                }
            }
        }
    }

    /// A bend's turn, radians per metre (1 / radius), at which its inside verge is left clear of hedgerow: about 55 m.
    static let bendClearTurn = 1.0 / 55

    /// Whether a point beside a road lies on the inside of a bend tighter than `bendClearTurn`.
    static func insideBend(_ road: RoadHit, x: Double, y: Double, map: WorldMap) -> Bool {
        // Back to the centre line, then 12 m either way along it.
        let dir = (x: cos(road.heading), y: sin(road.heading)), right = (x: sin(road.heading), y: -cos(road.heading))
        let foot = (x: x - right.x * road.distanceM * road.side, y: y - right.y * road.distanceM * road.side)
        guard let a = map.nearestRoad(x: foot.x - dir.x * 12, y: foot.y - dir.y * 12),
              let b = map.nearestRoad(x: foot.x + dir.x * 12, y: foot.y + dir.y * 12), a.road == road.road, b.road == road.road else {
            return false
        }
        let turn = remainder(b.heading - a.heading, 2 * .pi) / 24
        return abs(turn) > bendClearTurn && turn * road.side < 0
    }

    /// Whether a point lies on the inside of a bend of `road` tighter than `bendClearTurn`, judged where the road
    /// passes closest to it within 25 m of `metres`.
    static func insideBend(_ road: Road, near metres: Double, x: Double, y: Double) -> Bool {
        var best = (d: Double.infinity, m: metres)
        for m in stride(from: max(0, metres - 25), through: min(road.lengthM, metres + 25), by: 1) {
            let q = point(on: road, at: m), d = hypot(q.x - x, q.y - y)
            if d < best.d { best = (d, m) }
        }
        let q = point(on: road, at: best.m)
        // The point is left of the road (side -1) where the cross product is positive.
        let side = cos(q.heading) * (y - q.y) - sin(q.heading) * (x - q.x) > 0 ? -1.0 : 1.0
        return insideTurn(road, at: best.m, side: side) > bendClearTurn
    }

    /// The sharpest turn toward `side` (1 right, -1 left) within 10 m either way, 0 if it bends away: a lane's polyline
    /// can kink at a sample, so a bend's inside verge is judged by the whole bend, S-bends each side by its own.
    static func insideTurn(_ road: Road, at metres: Double, side: Double) -> Double {
        // Positive turn is to the left, whose inside is the left.
        stride(from: metres - 10, through: metres + 10, by: 2.5).map { max(0, -side * bendTurn(road, at: $0)) }.max() ?? 0
    }

    /// How sharply a road turns at a point, radians per metre over 24 m, positive to the left.
    static func bendTurn(_ road: Road, at metres: Double) -> Double {
        let a = point(on: road, at: max(0, metres - 12)).heading, b = point(on: road, at: min(road.lengthM, metres + 12)).heading
        return remainder(b - a, 2 * .pi) / 24
    }
}
