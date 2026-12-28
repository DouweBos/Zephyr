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

    /// Numbered plates at the hairpins (the kilometre stones are landmarks, by the climbs' segments) and a mark on top.
    static func climbFurniture(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        func inTile(_ s: RoadSample) -> Bool {
            s.x >= key.minX && s.x < key.minX + key.size && s.y >= key.minY && s.y < key.minY + key.size
        }
        for island in map.islands {
            guard key.minX < island.maxX, key.minX + key.size > island.minX, key.minY < island.maxY,
                  key.minY + key.size > island.minY,
                  let road = map.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction })
            else { continue }
            let s = road.samples, hw = road.halfWidth
            for (bend, number) in island.numberedHairpins(on: road) {
                // On the outside of the bend as riders come into it, facing them.
                let at = max(0, bend.index - 3)
                guard inTile(s[at]) else { continue }
                let face = facingRiders(s, at, offset: bend.turn * (hw + 1.4))
                out.place(.hairpinSign, hairpinPlate, transform: face)
                placeGlyphs(String(number), centre: hairpinFace.centre, height: hairpinFace.height, face: face, into: &out)
            }
        }
        snowWalls(key, map: map, into: &out)
        summitStations(key, map: map, into: &out)
        glaciers(key, map: map, into: &out)
    }

    /// Old snow ploughed back into one continuous wall on the uphill side of the Stelvio's road above 2550 m, 1.3 m
    /// high rising to 2.2 m toward the top, broken only where the ground falls away and at the odd lay-by.
    static func snowWalls(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        guard let island = map.islands.first(where: { $0.id == "stelvio-prato" }), key.minX < island.maxX, key.minX + key.size > island.minX,
              key.minY < island.maxY, key.minY + key.size > island.minY,
              let road = map.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction }) else { return }
        let hw = road.halfWidth
        for metres in stride(from: 0, to: road.lengthM - 60, by: 3.2) {
            let i = Int(metres / Route.spacing), s = road.samples[i], altitude = s.elevationM - island.elevationShift
            guard s.x >= key.minX, s.x < key.minX + key.size, s.y >= key.minY, s.y < key.minY + key.size, altitude > 2550,
                  Noise.fbm(metres / 140, 0.5, octaves: 2, seed: 0x5B) > -0.62 else { continue }
            let next = road.samples[min(road.samples.count - 1, i + 1)], heading = atan2(next.y - s.y, next.x - s.x)
            let right = (x: sin(heading), y: -cos(heading))
            func ground(_ side: Double) -> Double { map.height(x: s.x + right.x * (hw + 8) * side, y: s.y + right.y * (hw + 8) * side) }
            let side = ground(1) > ground(-1) ? 1.0 : -1.0
            guard ground(side) > s.elevationM + 0.5 else { continue }
            let t = metres / Route.spacing - Double(i)
            let x = s.x + (next.x - s.x) * t + right.x * (hw + 1) * side, y = s.y + (next.y - s.y) * t + right.y * (hw + 1) * side
            let height = 1.3 + 0.9 * smoothstep(2550, 2750, altitude) * (0.8 + 0.2 * Noise.fbm(metres / 150, 1.5, octaves: 2, seed: 0x5C))
            let base = s.elevationM + (next.elevationM - s.elevationM) * t - 0.1
            var transform = place(x, y, base, turn: Float(heading) + (side < 0 ? .pi : 0), scale: 1)
            transform.columns.1 *= Float(height)
            // Sheared up the road's grade, so its runs climb with the road rather than stepping.
            let grade = (next.elevationM - s.elevationM) / max(1, hypot(next.x - s.x, next.y - s.y))
            transform.columns.0.y = Float(grade * side)
            out.place(.snowBank, snowBanks[0], transform: transform)
        }
    }

    /// A kilometre stone's numbers: the kilometres to the top, and the next kilometre's gradient in whole percent.
    static func kilometreNumbers(_ mark: Landmark, _ face: simd_float4x4, into out: inout SceneryMeshes) {
        let f = kilometreFace
        placeGlyphs(String(mark.metresToGo / 1000), centre: f.km.centre, height: f.km.height, face: face, into: &out)
        placeGlyphs("\(Int((mark.grade * 100).rounded()))%", centre: f.grade.centre, height: f.grade.height, face: face, into: &out)
    }

    /// The Ventoux's weather station just past its top, straight ahead as riders crest; far tiles carry it too, so it's
    /// seen from below.
    static func summitStations(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for island in map.islands where island.id == "ventoux-bedoin" {
            guard let road = map.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction })
            else { continue }
            let s = road.samples, top = s[s.count - 1], before = s[max(0, s.count - 6)]
            let heading = atan2(top.y - before.y, top.x - before.x)
            let x = top.x + cos(heading) * 45, y = top.y + sin(heading) * 45
            guard x >= key.minX, x < key.minX + key.size, y >= key.minY, y < key.minY + key.size else { continue }
            out.place(.summitTower, summitTower,
                      transform: place(x, y, map.height(x: x, y: y) - 0.5, turn: Float(heading), scale: 1))
        }
    }

    /// A sign beside a road sample, `offset` metres right of travel (negative: left), its -x face toward riders coming.
    static func facingRiders(_ s: [RoadSample], _ i: Int, offset: Double) -> simd_float4x4 {
        let a = s[max(0, i - 1)], b = s[min(s.count - 1, i + 1)]
        let heading = atan2(b.y - a.y, b.x - a.x)
        return place(s[i].x + sin(heading) * offset, s[i].y - cos(heading) * offset, s[i].elevationM - 0.1, turn: Float(heading), scale: 1)
    }

    /// A placement beside a road sample, `offset` metres to the right of travel (negative: left), facing riders coming.
    static func roadside(_ s: [RoadSample], _ i: Int, offset: Double) -> simd_float4x4 {
        let a = s[max(0, i - 1)], b = s[min(s.count - 1, i + 1)]
        let heading = atan2(b.y - a.y, b.x - a.x)
        let x = s[i].x + sin(heading) * offset, y = s[i].y - cos(heading) * offset
        return place(x, y, s[i].elevationM - 0.1, turn: Float(heading) + .pi, scale: 1)
    }
}
