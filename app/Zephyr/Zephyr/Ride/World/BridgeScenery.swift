// Ride/World/BridgeScenery.swift
// Zephyr
//
// The climb islands' bridges, built from unit blocks stretched into place: stone piers and arches for the viaduct,
// concrete piers, pylons and stays for the cable-stayed bridge, piers and a girder for the long bridge, and rock
// armour along the causeway.

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    static func bridges(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for road in map.roads {
            guard let island = map.islands.first(where: { $0.footJunction == road.to && $0.bridgehead == road.from })
            else { continue }
            let s = road.samples, hw = road.halfWidth
            func inTile(_ i: Int) -> Bool {
                s[i].x >= key.minX && s[i].x < key.minX + key.size && s[i].y >= key.minY && s[i].y < key.minY + key.size
            }
            func point(_ i: Int, lift: Double = 0) -> SIMD3<Float> {
                SIMD3(Float(s[i].x), Float(s[i].elevationM + lift), Float(-s[i].y))
            }
            func ground(_ i: Int) -> Double { map.terrain(x: s[i].x, y: s[i].y) }
            switch island.bridge {
            case .causeway:
                // Rock armour down both banks, every 12 m.
                for i in stride(from: 0, to: s.count - 1, by: 1) where i % 2 == 0 && inTile(i) && ground(i) < 1 {
                    for side in [-1.0, 1.0] {
                        var m = roadside(s, i, offset: side * (hw + 4.5 + Double(i % 3)))
                        m.columns.3.y = Float(min(s[i].elevationM - 1.4, 0.4))
                        out.place(.rock, variant: i % 3, rocks[i % 3], transform: m * scale(1.6))
                    }
                }
            case .viaduct, .girder, .cableStayed:
                let stone = island.bridge == .viaduct
                let spacing = stone ? 5 : 6
                let thickness: Float = stone ? 2.6 : 1.8
                // The deck: a slab under the road from each sample to the next.
                for i in 0..<(s.count - 1) where inTile(i) && ground(i) < s[i].elevationM - 2 {
                    out.place(.deck, variant: stone ? 1 : 0, stone ? stoneBlock : concreteBlock,
                              transform: beam(point(i, lift: -0.05), point(i + 1, lift: -0.05), width: Float(hw * 2 + 1.4),
                                              depth: thickness))
                }
                parapets(road, stone: stone, key: key, map: map, into: &out)
                for i in stride(from: spacing, to: s.count - spacing, by: spacing) where inTile(i) {
                    let foot = max(ground(i), -40)
                    guard foot < s[i].elevationM - 4 else { continue }
                    let top = point(i, lift: -Double(thickness))
                    let base = SIMD3(top.x, Float(foot - 2), top.z)
                    let a = s[i - 1], b = s[i + 1], heading = Float(atan2(b.y - a.y, b.x - a.x))
                    out.place(.pier, variant: stone ? 1 : 0, stone ? stoneBlock : concreteBlock,
                              transform: column(base, top, heading: heading, along: stone ? 5 : 2.4,
                                                across: Float(hw * 2) * (stone ? 1.05 : 0.6)))
                }
                if island.bridge == .cableStayed { cableStays(s, key: key, map: map, into: &out) }
            }
        }
    }

    /// A parapet each side of a deck, a metre high, in 30 m lengths.
    static func parapets(_ road: Road, stone: Bool, key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let s = road.samples, offset = road.halfWidth + 0.5
        func edge(_ i: Int, _ side: Double) -> SIMD3<Float> {
            let a = s[max(0, i - 1)], b = s[min(s.count - 1, i + 1)], heading = atan2(b.y - a.y, b.x - a.x)
            return SIMD3(Float(s[i].x + sin(heading) * side * offset), Float(s[i].elevationM + 1),
                         Float(-(s[i].y - cos(heading) * side * offset)))
        }
        for i in stride(from: 0, to: s.count - 3, by: 3) where inTile(edge(i, 0), key)
            && map.terrain(x: s[i].x, y: s[i].y) < s[i].elevationM - 2 {
            for side in [-1.0, 1.0] {
                out.place(.deck, variant: stone ? 1 : 0, stone ? stoneBlock : concreteBlock,
                          transform: beam(edge(i, side), edge(i + 3, side), width: 0.4, depth: 1.05))
            }
        }
    }

    /// Two pylons over the deepest water, each with a fan of stays to the deck either side.
    static func cableStays(_ s: [RoadSample], key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let hw = Float(Road.climbHalfWidth)
        let over = s.indices.filter { map.terrain(x: s[$0].x, y: s[$0].y) < -5 }
        guard let first = over.first, let last = over.last, last - first > 80 else { return }
        let towers = [first + (last - first) / 3, first + 2 * (last - first) / 3]
        for t in towers {
            let a = s[t - 1], b = s[t + 1], heading = atan2(b.y - a.y, b.x - a.x)
            let right = SIMD3(Float(sin(heading)), 0, Float(cos(heading)))
            let deck = SIMD3(Float(s[t].x), Float(s[t].elevationM), Float(-s[t].y))
            let height: Float = 110
            for side: Float in [-1, 1] {
                let foot = deck + right * side * (hw + 2) - SIMD3(0, deck.y + 30, 0)
                let head = deck + right * side * 1.2 + SIMD3(0, height, 0)
                if inTile(foot, key) || inTile(head, key) {
                    out.place(.pylon, concreteBlock, transform: beam(foot, head, width: 3.2, depth: 3.2))
                }
                for k in stride(from: 3, through: 24, by: 3) {
                    for direction in [-1, 1] {
                        let j = t + direction * k
                        guard j > 0, j < s.count else { continue }
                        let anchor = SIMD3(Float(s[j].x), Float(s[j].elevationM + 0.3), Float(-s[j].y)) + right * side * (hw + 0.6)
                        let top = head - SIMD3(0, Float(k) * 1.6, 0)
                        guard inTile(anchor, key) else { continue }
                        out.place(.cable, cableBlock, transform: beam(anchor, top, width: 0.22, depth: 0.22))
                    }
                }
            }
        }
    }

    static func inTile(_ p: SIMD3<Float>, _ key: TileKey) -> Bool {
        Double(p.x) >= key.minX && Double(p.x) < key.minX + key.size && Double(-p.z) >= key.minY
            && Double(-p.z) < key.minY + key.size
    }

    static func scale(_ s: Float) -> simd_float4x4 { simd_float4x4(diagonal: SIMD4(s, s, s, 1)) }

    /// A unit block (1 m, its base at the origin, centred in x and z) stretched from `a` to `b`, hanging below that line.
    static func beam(_ a: SIMD3<Float>, _ b: SIMD3<Float>, width: Float, depth: Float) -> simd_float4x4 {
        let along = b - a, length = simd_length(along)
        let x = along / max(1e-4, length)
        let side = simd_cross(x, SIMD3(0, 1, 0))
        let z = simd_length(side) < 1e-3 ? SIMD3<Float>(0, 0, 1) : simd_normalize(side)
        let y = simd_cross(z, x)
        let centre = (a + b) / 2 - y * depth
        return simd_float4x4(SIMD4(x * length, 0), SIMD4(y * depth, 0), SIMD4(z * width, 0), SIMD4(centre, 1))
    }

    /// A unit block stood up from `base` to `top`, `along` metres along the road and `across` it.
    static func column(_ base: SIMD3<Float>, _ top: SIMD3<Float>, heading: Float, along: Float, across: Float) -> simd_float4x4 {
        let x = SIMD3(cos(heading), 0, -sin(heading)), z = SIMD3(sin(heading), 0, cos(heading))
        return simd_float4x4(SIMD4(x * along, 0), SIMD4(0, top.y - base.y, 0, 0), SIMD4(z * across, 0), SIMD4(base, 1))
    }

    // MARK: Models

    static let stoneBlock: SceneryMeshes = {
        var out = SceneryMeshes()
        out.rock = .box([0, 0.5, 0], size: [1, 1, 1])
        return out
    }()

    static let concreteBlock: SceneryMeshes = {
        var out = SceneryMeshes()
        out.wall = .box([0, 0.5, 0], size: [1, 1, 1])
        return out
    }()

    static let cableBlock: SceneryMeshes = {
        var out = SceneryMeshes()
        out.iron = .box([0, 0.5, 0], size: [1, 1, 1])
        return out
    }()

    /// A white kilometre stone with a red cap, as the cols' markers stand by the road.
    static let kmMarker: SceneryMeshes = {
        var out = SceneryMeshes()
        out.wall.append(.box([0, 0.5, 0], size: [0.22, 1.0, 0.5]))
        out.roof.append(.box([0, 1.08, 0], size: [0.24, 0.18, 0.52]))
        return out
    }()

    /// A hairpin sign: a white board on a dark post, its face towards riders coming up.
    static let hairpinSign: SceneryMeshes = {
        var out = SceneryMeshes()
        out.iron.append(.tube([0, -0.3, 0], [0, 2.2, 0], radius: 0.05))
        out.wall.append(.box([0.06, 2.1, 0], size: [0.05, 0.6, 0.9]))
        out.roof.append(.box([0.04, 2.1, 0], size: [0.04, 0.68, 0.98]))
        return out
    }()

    /// A summit station: a white tower with a red-banded mast, a landmark seen from far down the climb.
    static let summitTower: SceneryMeshes = {
        var out = SceneryMeshes()
        out.wall.append(.box([0, 4, 0], size: [16, 8, 12]))
        out.wall.append(.loft([[0, 8, 0], [0, 30, 0]], radii: [[3.2, 3.2], [2.6, 2.6]], sides: 16))
        out.wall.append(.ellipsoid([0, 32, 0], radii: [4, 3, 4], rings: 6, segments: 14))
        for band in 0..<4 {
            let y = 36 + Float(band) * 6
            out.roof.append(.loft([[0, y, 0], [0, y + 3, 0]], radii: [[0.7, 0.7], [0.6, 0.6]], sides: 8))
            out.wall.append(.loft([[0, y + 3, 0], [0, y + 6, 0]], radii: [[0.6, 0.6], [0.5, 0.5]], sides: 8))
        }
        return out
    }()
}
