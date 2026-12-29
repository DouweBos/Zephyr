// Ride/World/DrawnGround.swift
// Zephyr
//
// The ground as the finest terrain tiles draw it, so scenery stands on the 2 m triangles Zephyr World is sent rather
// than floating or sinking against the smooth height field.

import Foundation
import simd
import ZephyrKit

/// The ground as the finest terrain tiles draw it: heights on the 2 m lattice, split into the same triangles, or the
/// 4 m ones of a block away from the roads (`TerrainTiles.coarseBlocks`). Heights over a region are worked out once.
nonisolated struct DrawnGround {
    let map: WorldMap
    static let step = TileKey.sizes[0] / Double(TileKey.cells[0])
    private let i0: Int, j0: Int, n: Int
    private let heights: [Double]
    private let blocks = BlockCache()

    /// Whether each 4 m block (by its lower lattice corner) is drawn coarse, found as samples first land in it.
    private final class BlockCache: @unchecked Sendable {
        var coarse: [SIMD2<Int>: Bool] = [:]
    }

    init(map: WorldMap, minX: Double, minY: Double, size: Double) {
        self.map = map
        i0 = Int(floor(minX / Self.step)) - 1
        j0 = Int(floor(minY / Self.step)) - 1
        n = Int(size / Self.step) + 4
        var heights = [Double](repeating: 0, count: n * n)
        for j in 0..<n {
            for i in 0..<n { heights[j * n + i] = map.height(x: Double(i0 + i) * Self.step, y: Double(j0 + j) * Self.step) }
        }
        self.heights = heights
    }

    /// A lattice vertex as the tile holding `block` draws it: one inside or on the edge of a coarse block of that tile
    /// lies on its triangles (a-b-c, a-c-d); a tile doesn't know its neighbours' blocks.
    private func lattice(_ i: Int, _ j: Int, in block: SIMD2<Int>) -> Double {
        let cells = TileKey.cells[0]
        func coarse(_ c: SIMD2<Int>) -> Bool {
            c.x.floorDiv(cells) == block.x.floorDiv(cells) && c.y.floorDiv(cells) == block.y.floorDiv(cells) && isCoarse(c)
        }
        switch (i & 1, j & 1) {
        case (1, 1):
            if coarse(SIMD2(i - 1, j - 1)) { return (raw(i - 1, j - 1) + raw(i + 1, j + 1)) / 2 }
        case (1, 0):
            if coarse(SIMD2(i - 1, j)) || coarse(SIMD2(i - 1, j - 2)) { return (raw(i - 1, j) + raw(i + 1, j)) / 2 }
        case (0, 1):
            if coarse(SIMD2(i, j - 1)) || coarse(SIMD2(i - 2, j - 1)) { return (raw(i, j - 1) + raw(i, j + 1)) / 2 }
        default:
            break
        }
        return raw(i, j)
    }

    private func raw(_ i: Int, _ j: Int) -> Double {
        let li = i - i0, lj = j - j0
        guard li >= 0, lj >= 0, li < n, lj < n else { return map.height(x: Double(i) * Self.step, y: Double(j) * Self.step) }
        return heights[lj * n + li]
    }

    func sample(_ x: Double, _ y: Double) -> (height: Double, normalY: Float) {
        var gx = x / Self.step, gy = y / Self.step
        var i = Int(floor(gx)), j = Int(floor(gy)), span = 1
        let corner = SIMD2(i - (i & 1), j - (j & 1))
        if isCoarse(corner) {
            (i, j, span) = (corner.x, corner.y, 2)
            gx = (gx - Double(i)) / 2 + Double(i)
            gy = (gy - Double(j)) / 2 + Double(j)
        }
        let fx = gx - Double(i), fy = gy - Double(j)
        let a = lattice(i, j, in: corner), b = lattice(i + span, j, in: corner)
        let c = lattice(i + span, j + span, in: corner), d = lattice(i, j + span, in: corner)
        let h: Double, sx: Double, sy: Double
        if fx >= fy {
            h = a + (b - a) * fx + (c - b) * fy
            sx = b - a
            sy = c - b
        } else {
            h = a + (d - a) * fy + (c - d) * fx
            sx = c - d
            sy = d - a
        }
        let run = Self.step * Double(span)
        let normal = simd_normalize(SIMD3(Float(-sx / run), 1, Float(sy / run)))
        return (h, normal.y)
    }

    private func isCoarse(_ corner: SIMD2<Int>) -> Bool {
        if let known = blocks.coarse[corner] { return known }
        let coarse = !(0...2).contains { dj in
            (0...2).contains { di in
                let x = Double(corner.x + di) * Self.step, y = Double(corner.y + dj) * Self.step
                return (map.nearestRoad(x: x, y: y)?.roadsideM ?? 99) < TileKey.fineReachM
            }
        }
        blocks.coarse[corner] = coarse
        return coarse
    }

    /// The top of what's drawn at (`x`, `y`) in a tile whose road ribbon is lifted `lift`: the nearest road's ribbon
    /// (pavement, kerb, verge), built as its tile builds it, where it covers the ground, else the ground, so people
    /// stand on it rather than in it.
    static func surface(_ x: Double, _ y: Double, map: WorldMap, ground: DrawnGround?, lift: Double) -> Double {
        let below = ground?.sample(x, y).height ?? map.height(x: x, y: y)
        guard let hit = map.nearestRoad(x: x, y: y) else { return below }
        let road = map.roads[hit.road], last = road.samples.count - 1
        let i = Int(hit.alongM / Route.spacing)
        var ribbon = WorldMesh()
        TerrainTiles.ribbon(road, from: max(0, i - 2), to: min(last, i + 3), lift: lift, into: &ribbon)
        return max(below, ribbon.top(x: Float(x), z: Float(-y)).map(Double.init) ?? below)
    }
}

nonisolated extension WorldMesh {
    /// The highest point of the mesh straight down through (`x`, `z`), if any triangle covers it.
    func top(x: Float, z: Float) -> Float? {
        var best: Float?
        for t in stride(from: 0, to: indices.count, by: 3) {
            let a = positions[Int(indices[t])], b = positions[Int(indices[t + 1])], c = positions[Int(indices[t + 2])]
            let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
            guard abs(d) > 1e-9 else { continue }
            let u = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
            let v = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
            guard u >= -1e-4, v >= -1e-4, u + v <= 1 + 1e-4 else { continue }
            best = max(best ?? -.infinity, u * a.y + v * b.y + (1 - u - v) * c.y)
        }
        return best
    }
}

private extension Int {
    func floorDiv(_ d: Int) -> Int { self >= 0 ? self / d : -((-self + d - 1) / d) }
}
