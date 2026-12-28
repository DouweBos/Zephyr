// Ride/World/InlandWater.swift
// Zephyr
//
// Aeolia's rivers, canals and lake as flat water over the tile's grid at each point's water level. Quads run out
// past the banks, where the ground, higher than the water, hides them; the sea has its own plane.

import Foundation
import simd
import ZephyrKit

nonisolated extension TerrainTiles {
    static func water(_ key: TileKey) -> WorldMesh {
        var mesh = WorldMesh()
        let cells = TileKey.cells[key.level], step = key.step, n = cells + 1
        // The sea's plane covers estuaries; water at its level would flicker against it.
        let levels = (0..<(n * n)).map { k -> Double? in
            let x = key.minX + Double(k % n) * step, y = key.minY + Double(k / n) * step
            return IslandTerrain.waterLevel(x: x, y: y).flatMap { $0 > IslandTerrain.seaLevel + 0.3 ? $0 : nil }
        }
        guard levels.contains(where: { $0 != nil }) else { return mesh }
        for j in 0..<cells {
            for i in 0..<cells {
                let corners = [j * n + i, j * n + i + 1, (j + 1) * n + i + 1, (j + 1) * n + i]
                let known = corners.compactMap { levels[$0] }
                guard !known.isEmpty else { continue }
                let fill = known.reduce(0, +) / Double(known.count)
                let ids = corners.map { k in
                    let x = key.minX + Double(k % n) * step, y = key.minY + Double(k / n) * step
                    return mesh.vertex(world(x, y, levels[k] ?? fill), [0, 1, 0])
                }
                mesh.triangle(ids[0], ids[1], ids[2])
                mesh.triangle(ids[0], ids[2], ids[3])
            }
        }
        return mesh
    }

    /// The polder's ditches as water, on near tiles: the terrain shader's lines every 70 m east and 210 m north, round
    /// each parcel, where the ground is polder and clear of the road. A film just over the flat fields, inside the
    /// muddy banks the shader paints.
    static func ditches(_ key: TileKey, map: WorldMap) -> WorldMesh {
        var mesh = WorldMesh()
        guard key.level == 0 else { return mesh }
        let half = 1.7, piece = 4.0
        func wet(_ x: Double, _ y: Double) -> Bool {
            IslandTerrain.polder(x: x, y: y) >= 0.55 && (map.nearestRoad(x: x, y: y)?.roadsideM ?? 999) > 13
                && IslandTerrain.waterLevel(x: x, y: y) == nil && map.island(x: x, y: y) == nil
        }
        func strip(_ a: (Double, Double), _ b: (Double, Double), across: (Double, Double)) {
            guard wet((a.0 + b.0) / 2, (a.1 + b.1) / 2) else { return }
            let ha = map.height(x: a.0, y: a.1) + 0.05, hb = map.height(x: b.0, y: b.1) + 0.05
            let ids = [world(a.0 - across.0, a.1 - across.1, ha), world(b.0 - across.0, b.1 - across.1, hb),
                       world(b.0 + across.0, b.1 + across.1, hb), world(a.0 + across.0, a.1 + across.1, ha)]
                .map { mesh.vertex($0, [0, 1, 0]) }
            // Facing up, counter-clockwise from above: the east-running strips go round the other way.
            if across.0 > 0 {
                mesh.triangle(ids[0], ids[2], ids[1])
                mesh.triangle(ids[0], ids[3], ids[2])
            } else {
                mesh.triangle(ids[0], ids[1], ids[2])
                mesh.triangle(ids[0], ids[2], ids[3])
            }
        }
        for x in stride(from: ceil(key.minX / 70) * 70, to: key.minX + key.size, by: 70) {
            for y in stride(from: key.minY, to: key.minY + key.size, by: piece) {
                strip((x, y), (x, y + piece), across: (half, 0))
            }
        }
        for y in stride(from: ceil(key.minY / 210) * 210, to: key.minY + key.size, by: 210) {
            for x in stride(from: key.minX, to: key.minX + key.size, by: piece) {
                strip((x, y), (x + piece, y), across: (0, half))
            }
        }
        return mesh
    }
}
