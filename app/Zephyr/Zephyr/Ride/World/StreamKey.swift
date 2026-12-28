// Ride/World/StreamKey.swift
// Zephyr
//
// What the built-in world streams as one entity: each near tile on its own, the far ones merged by block, since
// RealityKit's cost grows with entities and draw calls far more than with the few triangles a far tile has.

import Foundation
import simd
import ZephyrKit

nonisolated struct StreamKey: Hashable, Sendable {
    let level: Int
    /// Its tiles, sorted, so the same set always makes the same key.
    let tiles: [TileKey]

    /// Far tiles merge by block: level 2's kilometre tiles two by two, so blocks behind the camera still cull, and
    /// level 3's four-kilometre tiles four by four.
    static let mergedFrom = 2
    static func block(_ level: Int) -> Int { level == 2 ? 2 : 4 }

    static func grouping(_ keys: Set<TileKey>) -> Set<StreamKey> {
        var out = Set<StreamKey>()
        var blocks: [SIMD3<Int>: [TileKey]] = [:]
        for key in keys {
            guard key.level >= mergedFrom else {
                out.insert(StreamKey(level: key.level, tiles: [key]))
                continue
            }
            let size = Double(block(key.level))
            let at = SIMD3(key.level, Int(floor(Double(key.x) / size)), Int(floor(Double(key.y) / size)))
            blocks[at, default: []].append(key)
        }
        for (at, tiles) in blocks {
            out.insert(StreamKey(level: at.x, tiles: tiles.sorted { ($0.x, $0.y) < ($1.x, $1.y) }))
        }
        return out
    }

    var center: SIMD2<Double> { tiles.reduce(SIMD2<Double>.zero) { $0 + $1.center } / Double(max(1, tiles.count)) }
}

nonisolated extension TerrainTiles {
    /// A stream key's tiles built and merged into one geometry.
    static func build(_ key: StreamKey, world map: WorldMap = .aeolia) -> TileGeometry {
        var merged = build(key.tiles[0], world: map)
        for tile in key.tiles.dropFirst() {
            let more = build(tile, world: map)
            merged.terrain.append(more.terrain)
            merged.road.append(more.road)
            merged.water.append(more.water)
            merged.scenery.append(more.scenery, transform: matrix_identity_float4x4)
            merged.scenery.instances += more.scenery.instances
        }
        return merged
    }
}
