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
}
