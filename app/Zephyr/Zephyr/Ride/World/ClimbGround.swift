// Ride/World/ClimbGround.swift
// Zephyr
//
// The ground's cover for the terrain shaders, on Aeolia or a climb island, and the far tiles that reach the islands.

import Foundation
import ZephyrKit

nonisolated extension TerrainTiles {
    /// The forest share, and uv.y: on Aeolia how much is polder (0 to 1); on a climb island negative, packing its
    /// rock share in ninths, its snow share in ninths times ten and its alpine share as the fraction:
    /// −(1 + rock ninths + 10 × snow ninths + alpine).
    static func groundCover(_ x: Double, _ y: Double, height: Double, level: Int, map: WorldMap) -> (forest: Double, packed: Float) {
        guard let island = map.island(x: x, y: y) else {
            let forest = level >= 2 ? IslandTerrain.forest(x: x, y: y, elevationM: height) : 0
            return (forest, Float(IslandTerrain.polder(x: x, y: y)))
        }
        let altitude = height - island.elevationShift
        let cover = island.cover(x: x, y: y)
        let treeLine = island.id == "ventoux-bedoin" ? 1650.0 : 2150.0
        // Packed at every level: Zephyr World's woods and the shaders' forest floor follow the island's own map.
        let forest = cover == .forest ? smoothstep(treeLine, treeLine - 250, altitude) : 0
        let glacier = cover == .water && altitude > 2000
        let snow = glacier ? 1 : snowShare(x: x, y: y, altitude: altitude)
        let rock = cover == .rock && snow < 0.5 ? 1.0 : 0
        let alpine = min(0.99, smoothstep(treeLine - 300, treeLine + 100, altitude))
        return (forest, Float(-(1 + (rock * 9).rounded() + 10 * (snow * 9).rounded() + alpine)))
    }

    /// Old snow lying in patches from about 2600 m, most of the ground by 3000 m: the Stelvio's top and the peaks round it.
    static func snowShare(x: Double, y: Double, altitude: Double) -> Double {
        let patches = Noise.fbm(x / 160, y / 160, octaves: 3, seed: 0x5A0)
        return smoothstep(-0.05, 0.1, patches - 0.6 + 0.8 * smoothstep(2550, 3000, altitude)) * smoothstep(2550, 2700, altitude)
    }
}

nonisolated extension WorldMap {
    /// Junctions with a village round them: all but the climbs' tops.
    var towns: [Junction] {
        let tops = Set(islands.map(\.topJunction))
        return junctions.filter { !tops.contains($0.id) }
    }
}

nonisolated extension TileKey {
    /// Every 4 km tile with land in it, Aeolia's and the climb islands'.
    static let farTiles: [TileKey] = {
        let map = WorldMap.aeolia
        var spans = [(-4, -3, 3, 2)]
        for island in map.islands {
            spans.append((Int(floor(island.minX / 4096)), Int(floor(island.minY / 4096)),
                          Int(floor(island.maxX / 4096)), Int(floor(island.maxY / 4096))))
        }
        var out = Set<TileKey>()
        for (x0, y0, x1, y1) in spans {
            for tx in x0...x1 {
                for ty in y0...y1 {
                    let key = TileKey(level: 3, x: tx, y: ty)
                    let land = stride(from: 0.0, through: 4096, by: 512).contains { dx in
                        stride(from: 0.0, through: 4096, by: 512).contains { dy in
                            map.terrain(x: key.minX + dx, y: key.minY + dy) > -8
                        }
                    }
                    if land || (abs(tx) <= 4 && abs(ty) <= 3) { out.insert(key) }
                }
            }
        }
        return out.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
    }()
}
