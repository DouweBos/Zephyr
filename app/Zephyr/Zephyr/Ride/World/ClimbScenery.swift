// Ride/World/ClimbScenery.swift
// Zephyr
//
// The classic climbs' islands: what grows by their land cover and real altitude, kilometre stones and hairpin signs
// up the road, a mark on each summit, and the bridges out to them.

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    // What grows on a climb island: woods where OSM has forest, conifers taking over with altitude and thinning out
    // at the tree line, scattered trees in the meadows, scree and boulders where it's rock.
    // swiftlint:disable:next function_parameter_count
    static func chooseOnIsland(_ island: ClimbIsland, x: Double, y: Double, h: Double, roll: Double, pick: Double,
                               slope: Double, roadside: Double) -> Choice? {
        guard h > 3.5 else { return nil }
        let altitude = h - island.elevationShift
        let treeLine = island.id == "ventoux-bedoin" ? 1650.0 : 2150.0
        let trees = smoothstep(treeLine, treeLine - 250, altitude)
        let conifers = smoothstep(650, 1150, altitude)
        func tree() -> Choice { pick < conifers ? .conifer(Int(pick * 997) % 2) : .broadleaf(Int(pick * 997) % 3) }
        if slope > 0.75 { return roll < 0.05 ? .rock(Int(pick * 3), scale: 1.8) : nil }
        switch island.cover(x: x, y: y) {
        case .forest:
            return roll < 0.5 * trees + 0.02 ? tree() : nil
        case .rock:
            return roll < 0.07 ? .rock(Int(pick * 3), scale: Float(1.0 + pick)) : nil
        case .village, .water:
            return nil
        case .grass, .unknown:
            if roadside < 24, roll < 0.04 * trees { return .shrub(Int(pick * 997) % shrubs.count) }
            if roll < 0.035 * trees { return tree() }
            return roll > 0.985 ? .rock(Int(pick * 3), scale: Float(0.6 + pick)) : nil
        }
    }

    /// Kilometre stones up each climb, hairpin signs at each bend and a mark on top.
    static func climbFurniture(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let hw = WorldMap.roadHalfWidth
        func inTile(_ s: RoadSample) -> Bool {
            s.x >= key.minX && s.x < key.minX + key.size && s.y >= key.minY && s.y < key.minY + key.size
        }
        for island in map.islands {
            guard key.minX < island.maxX, key.minX + key.size > island.minX, key.minY < island.maxY,
                  key.minY + key.size > island.minY,
                  let road = map.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction })
            else { continue }
            let s = road.samples
            for km in stride(from: 100, to: s.count - 1, by: 100) where inTile(s[km]) {
                out.place(.kmMarker, kmMarker, transform: roadside(s, km, offset: hw + 1.4))
            }
            for bend in ClimbFurniture.hairpins(s) where inTile(s[bend.index]) {
                // On the outside of the bend, facing riders on their way up.
                out.place(.hairpinSign, hairpinSign, transform: roadside(s, bend.index, offset: bend.turn * (hw + 2.2)))
            }
            if let top = s.last, inTile(top) {
                var m = roadside(s, s.count - 1, offset: hw + 34)
                m.columns.3.y = Float(map.height(x: Double(m.columns.3.x), y: -Double(m.columns.3.z)) - 0.5)
                out.place(.summitTower, summitTower, transform: m)
            }
        }
    }

    /// A placement beside a road sample, `offset` metres to the right of travel (negative: left), facing riders coming.
    static func roadside(_ s: [RoadSample], _ i: Int, offset: Double) -> simd_float4x4 {
        let a = s[max(0, i - 1)], b = s[min(s.count - 1, i + 1)]
        let heading = atan2(b.y - a.y, b.x - a.x)
        let x = s[i].x + sin(heading) * offset, y = s[i].y - cos(heading) * offset
        return place(x, y, s[i].elevationM - 0.1, turn: Float(heading) + .pi, scale: 1)
    }
}

/// Where a climb's hairpins are: the road turning back on itself within a short way.
nonisolated enum ClimbFurniture {
    struct Bend {
        let index: Int
        /// 1 turning left, -1 turning right.
        let turn: Double
    }

    /// Bends turning 150° or more within 120 m, one per bend, at its apex.
    static func hairpins(_ s: [RoadSample]) -> [Bend] {
        guard s.count > 30 else { return [] }
        let span = 6
        func heading(_ i: Int) -> Double {
            let a = s[max(0, i - 1)], b = s[min(s.count - 1, i + 1)]
            return atan2(b.y - a.y, b.x - a.x)
        }
        var out: [Bend] = []
        var i = span
        while i < s.count - span {
            let turn = (i - span..<i + span).reduce(0.0) { $0 + remainder(heading($1 + 1) - heading($1), 2 * .pi) }
            if abs(turn) > 150 * .pi / 180 {
                out.append(Bend(index: i, turn: turn > 0 ? 1 : -1))
                i += span * 3
            } else {
                i += 1
            }
        }
        return out
    }
}
