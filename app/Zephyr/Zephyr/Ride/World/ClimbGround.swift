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
    static func groundCover(_ x: Double, _ y: Double, height: Double, level: Int, map: WorldMap,
                            road: RoadHit? = nil) -> (forest: Double, packed: Float) {
        guard let island = map.island(x: x, y: y) else {
            let forest = level >= 2 ? IslandTerrain.forest(x: x, y: y, elevationM: height) : 0
            return (forest, Float(IslandTerrain.polder(x: x, y: y)))
        }
        let altitude = height - island.elevationShift
        let cover = island.cover(x: x, y: y)
        let treeLine = island.id == "ventoux-bedoin" ? 1650.0 : 2150.0
        // Packed at every level: Zephyr World's woods and the shaders' forest floor follow the island's own map.
        let forest = cover == .forest ? smoothstep(treeLine, treeLine - 250, altitude) : 0
        let glacier = (cover == .water && altitude > 2000) || (altitude > 2300 && ClimbGlaciers.onIce(x: x, y: y))
        // The snowfield the Stelvio's ploughed walls bank into, on the uphill side of the road.
        let banked = road.map { island.id == "stelvio-prato" && $0.elevationM - island.elevationShift > 2550
            && (3...14).contains($0.roadsideM) && height > $0.elevationM + 0.5 } ?? false
        let snow = glacier || banked ? 1 : ClimbGlaciers.snow(x: x, y: y, altitude: altitude, map: map)
        // Above the Alps' pastures, tundra: short turf in patches between scree and stones.
        let patchiness = min(max(0.45 + 0.4 * Noise.fbm(x / 60, y / 60, octaves: 3, seed: 0x7D), 0.15), 0.85)
        let tundra = island.id == "ventoux-bedoin" ? 0 : smoothstep(2250, 2450, altitude) * patchiness
        let rock = snow < 0.5 ? (cover == .rock ? 1.0 : tundra) : 0
        let alpine = min(0.99, smoothstep(treeLine - 300, treeLine + 100, altitude))
        return (forest, Float(-(1 + (rock * 9).rounded() + 10 * (snow * 9).rounded() + alpine)))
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
    /// Every 4 km tile with land in it, Aeolia's and the climb islands', imported routes' included.
    static var farTiles: [TileKey] { farTilesMemo.value(for: .aeolia, build: farTiles(on:)) }
    private static let farTilesMemo = WorldMemo<[TileKey]>()

    private static func farTiles(on map: WorldMap) -> [TileKey] {
        let e = IslandTerrain.extent
        var spans = [(Int(floor(e.minX / 4096)), Int(floor(e.minY / 4096)), Int(floor(e.maxX / 4096)), Int(floor(e.maxY / 4096)))]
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
    }
}
