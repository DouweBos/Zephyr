// Ride/World/TerrainTiles.swift
// Zephyr
//
// The island's ground in square tiles, finer near the rider: four nested rings, each snapped to the tiles of the next,
// so they never overlap. Tiles carry skirts so a coarse neighbour never shows a crack. Near tiles also carry their
// stretch of road. World space: x east, y up, z south (z = -north).

import Foundation
import simd
import ZephyrKit

/// A tile of one level of detail.
nonisolated struct TileKey: Hashable, Sendable {
    let level: Int
    let x: Int
    let y: Int

    /// Level 0 and 1 share 256 m tiles at 2 m and 16 m; level 2 is 1 km at 64 m; level 3 is 4 km at 256 m. Level 0's
    /// 2 m holds a roadside bank's steep face, which a 4 m lattice smoothed into a gentle rise; away from the roads it
    /// is drawn at 4 m (`fineReachM`).
    static let sizes: [Double] = [256, 256, 1024, 4096]
    static let cells = [128, 16, 16, 16]

    /// How near a road level 0's ground keeps its 2 m triangles; past it, 4 m ones, which is all the slopes there need.
    static let fineReachM = 18.0

    var size: Double { Self.sizes[level] }
    var step: Double { size / Double(Self.cells[level]) }
    var minX: Double { Double(x) * size }
    var minY: Double { Double(y) * size }
    var center: SIMD2<Double> { SIMD2(minX + size / 2, minY + size / 2) }

    /// The tiles to show around a point, by level.
    static func wanted(around x: Double, _ y: Double) -> Set<TileKey> {
        func index(_ v: Double, _ size: Double) -> Int { Int(floor(v / size)) }
        var out = Set<TileKey>()
        let x0 = index(x, 256), y0 = index(y, 256)
        let x2 = index(x, 1024), y2 = index(y, 1024)
        let x3 = index(x, 4096), y3 = index(y, 4096)
        for dx in -1...1 { for dy in -1...1 { out.insert(TileKey(level: 0, x: x0 + dx, y: y0 + dy)) } }
        // Level 1 fills the 3 x 3 kilometre tiles round the rider, less what level 0 covers.
        for tx in (x2 - 1) * 4..<(x2 + 2) * 4 {
            for ty in (y2 - 1) * 4..<(y2 + 2) * 4 where abs(tx - x0) > 1 || abs(ty - y0) > 1 {
                out.insert(TileKey(level: 1, x: tx, y: ty))
            }
        }
        // Level 2 fills the 3 x 3 four-kilometre tiles, less level 1's block.
        for tx in (x3 - 1) * 4..<(x3 + 2) * 4 {
            for ty in (y3 - 1) * 4..<(y3 + 2) * 4 where abs(tx - x2) > 1 || abs(ty - y2) > 1 {
                out.insert(TileKey(level: 2, x: tx, y: ty))
            }
        }
        // Level 3 covers the rest of the island and the climb islands off its coast.
        for far in farTiles where abs(far.x - x3) > 1 || abs(far.y - y3) > 1 { out.insert(far) }
        return out
    }

    /// `wanted(around:)` with the level 0 tiles along the way to `ahead` too, in place of the level 1 tiles under them,
    /// so a rider going fast arrives on road that's already built. `ahead` stays within level 1's ring.
    static func wanted(around x: Double, _ y: Double, ahead: SIMD2<Double>) -> Set<TileKey> {
        var out = wanted(around: x, y)
        let reach = ahead - SIMD2(x, y)
        let steps = Int((simd_length(reach) / 128).rounded(.up))
        guard steps > 0 else { return out }
        for s in 1...steps {
            let p = SIMD2(x, y) + reach * (Double(s) / Double(steps))
            let i = Int(floor(p.x / 256)), j = Int(floor(p.y / 256))
            for dx in -1...1 {
                for dy in -1...1 {
                    out.remove(TileKey(level: 1, x: i + dx, y: j + dy))
                    out.insert(TileKey(level: 0, x: i + dx, y: j + dy))
                }
            }
        }
        return out
    }

    func overlaps(_ other: TileKey) -> Bool {
        minX < other.minX + other.size && other.minX < minX + size && minY < other.minY + other.size && other.minY < minY + size
    }

    /// Whether a tile no longer wanted can go: only once every wanted tile over its ground, at any level, is in, so a
    /// rider outrunning the near tiles never sees the sea through a hole.
    static func canDrop(_ key: TileKey, wanted: Set<TileKey>, delivered: Set<TileKey>) -> Bool {
        !wanted.contains(key) && wanted.allSatisfy { !$0.overlaps(key) || delivered.contains($0) }
    }
}

/// A tile's meshes, by what they're painted with.
nonisolated struct TileGeometry: Sendable {
    let key: TileKey
    var terrain = WorldMesh()
    var road = WorldMesh()
    var scenery = SceneryMeshes()
    /// Rivers, canals and the lake, flat at their own levels; the ground hides what lies under its banks.
    var water = WorldMesh()
}

nonisolated enum TerrainTiles {
    static func world(_ x: Double, _ y: Double, _ h: Double) -> SIMD3<Float> { SIMD3(Float(x), Float(h), Float(-y)) }

    static func build(_ key: TileKey, world map: WorldMap = .aeolia) -> TileGeometry {
        var tile = TileGeometry(key: key)
        tile.terrain = terrain(key, map: map)
        if key.level <= 1 { tile.road = roads(key, map: map) }
        if key.level <= 2 { tile.water = water(key) }
        tile.water.append(ditches(key, map: map))
        if key.level == 0 || (key.level == 1 && key.isNear) {
            tile.scenery = Scenery.scatter(key, map: map)
        } else {
            tile.scenery = Scenery.farScatter(key, map: map)
            Scenery.summitStations(key, map: map, into: &tile.scenery)
            Scenery.glaciers(key, map: map, into: &tile.scenery)
        }
        return tile
    }

    /// Height of the ground where it's drawn, coarse tiles sinking a little beside roads so they never poke through.
    static func groundHeight(_ x: Double, _ y: Double, level: Int, map: WorldMap) -> (height: Double, road: RoadHit?) {
        let road = map.nearestRoad(x: x, y: y)
        var h = map.height(x: x, y: y)
        if level > 0, let road { h -= 1.2 * smoothstep(26, 10, road.roadsideM) }
        return (h, road)
    }

    static func terrain(_ key: TileKey, map: WorldMap) -> WorldMesh {
        var mesh = WorldMesh()
        let cells = TileKey.cells[key.level], step = key.step
        let n = cells + 1
        var heights = [Double](repeating: 0, count: n * n)
        var uvs = [SIMD2<Float>](repeating: .zero, count: n * n)
        var near = [Bool](repeating: false, count: n * n)
        for j in 0..<n {
            for i in 0..<n {
                let x = key.minX + Double(i) * step, y = key.minY + Double(j) * step
                let ground = groundHeight(x, y, level: key.level, map: map)
                heights[j * n + i] = ground.height
                let cover = groundCover(x, y, height: ground.height, level: key.level, map: map, road: ground.road)
                // uv.x packs metres to the road (under 100) with the forest share in tenths above it.
                var roadside = min(99.0, max(0, ground.road?.roadsideM ?? 99))
                // Under 14 m Zephyr World grows no woods: the landmarks stand in the open.
                if key.level < 2, Scenery.inGlade(x: x, y: y) { roadside = min(roadside, 13.5) }
                uvs[j * n + i] = SIMD2(Float((cover.forest * 9).rounded() * 100 + roadside), cover.packed)
                near[j * n + i] = (ground.road?.roadsideM ?? 99) < TileKey.fineReachM
            }
        }
        let coarse = key.level == 0 ? coarseBlocks(cells: cells, near: near, heights: &heights) : []
        func normal(_ i: Int, _ j: Int) -> SIMD3<Float> {
            let l = heights[j * n + max(0, i - 1)], r = heights[j * n + min(n - 1, i + 1)]
            let d = heights[max(0, j - 1) * n + i], u = heights[min(n - 1, j + 1) * n + i]
            let sx = Double(min(n - 1, i + 1) - max(0, i - 1)) * step, sy = Double(min(n - 1, j + 1) - max(0, j - 1)) * step
            // World z runs south, so the north slope flips sign.
            return simd_normalize(SIMD3(Float(-(r - l) / sx), 1, Float((u - d) / sy)))
        }
        for j in 0..<n {
            for i in 0..<n {
                let x = key.minX + Double(i) * step, y = key.minY + Double(j) * step
                mesh.vertex(world(x, y, heights[j * n + i]), normal(i, j), uvs[j * n + i])
            }
        }
        for j in 0..<cells {
            for i in 0..<cells {
                if !coarse.isEmpty, coarse[(j / 2) * (cells / 2) + i / 2] {
                    guard i % 2 == 0, j % 2 == 0 else { continue }
                    let a = UInt32(j * n + i), b = a + 2, c = a + 2 * UInt32(n) + 2, d = a + 2 * UInt32(n)
                    mesh.triangle(a, b, c)
                    mesh.triangle(a, c, d)
                    continue
                }
                let a = UInt32(j * n + i), b = a + 1, c = a + UInt32(n) + 1, d = a + UInt32(n)
                mesh.triangle(a, b, c)
                mesh.triangle(a, c, d)
            }
        }
        // Skirts: a curtain down from each edge, hiding the gap to a coarser neighbour.
        let drop = step * 0.6 + 2
        let edges: [[Int]] = [
            (0..<n).map { $0 }, (0..<n).map { (n - 1) * n + $0 }, (0..<n).map { $0 * n }, (0..<n).map { $0 * n + n - 1 }
        ]
        for (e, edge) in edges.enumerated() {
            let lowered = edge.map { k -> UInt32 in
                var p = mesh.positions[k]
                p.y -= Float(drop)
                return mesh.vertex(p, mesh.normals[k], mesh.uvs[k])
            }
            for k in 0..<(edge.count - 1) {
                let a = UInt32(edge[k]), b = UInt32(edge[k + 1]), c = lowered[k + 1], d = lowered[k]
                if e == 1 || e == 2 {
                    mesh.triangle(a, b, c)
                    mesh.triangle(a, c, d)
                } else {
                    mesh.triangle(a, c, b)
                    mesh.triangle(a, d, c)
                }
            }
        }
        return mesh
    }

    /// Which 4 m blocks of a level 0 tile are far enough from every road to draw as two triangles. Their middle and edge
    /// vertices are moved onto those triangles, so a finer neighbour meets them without a crack and Zephyr World's
    /// ground cover, sampling the 2 m lattice, stands on the ground drawn.
    static func coarseBlocks(cells: Int, near: [Bool], heights: inout [Double]) -> [Bool] {
        let n = cells + 1, blocks = cells / 2
        var coarse = [Bool](repeating: false, count: blocks * blocks)
        for bj in 0..<blocks {
            for bi in 0..<blocks {
                let a = 2 * bj * n + 2 * bi
                coarse[bj * blocks + bi] = !(0...2).contains { dj in (0...2).contains { di in near[a + dj * n + di] } }
            }
        }
        for bj in 0..<blocks {
            for bi in 0..<blocks where coarse[bj * blocks + bi] {
                let a = 2 * bj * n + 2 * bi, b = a + 2, c = a + 2 * n + 2, d = a + 2 * n
                // Triangles a-b-c and a-c-d: edge midpoints halve their edge, the middle halves the diagonal.
                heights[a + 1] = (heights[a] + heights[b]) / 2
                heights[d + 1] = (heights[d] + heights[c]) / 2
                heights[a + n] = (heights[a] + heights[d]) / 2
                heights[b + n] = (heights[b] + heights[c]) / 2
                heights[a + n + 1] = (heights[a] + heights[c]) / 2
            }
        }
        return coarse
    }

    /// The asphalt road's cross-section, for scenery that lines it.
    static let across = RoadProfile.across(.asphalt)

    /// The tile's share of each road: every segment whose middle falls in the tile, as ribbons.
    static func roads(_ key: TileKey, map: WorldMap) -> WorldMesh {
        var mesh = WorldMesh()
        let lift = roadLift(key)
        for road in map.roads {
            let s = road.samples
            var run: [Int] = []
            func flush() {
                guard !run.isEmpty else { return }
                ribbon(road, from: run[0], to: run[run.count - 1] + 1, lift: lift, into: &mesh)
                run = []
            }
            for i in 0..<(s.count - 1) {
                let mx = (s[i].x + s[i + 1].x) / 2, my = (s[i].y + s[i + 1].y) / 2
                if mx >= key.minX, mx < key.minX + key.size, my >= key.minY, my < key.minY + key.size {
                    if let last = run.last, last != i - 1 { flush() }
                    run.append(i)
                } else { flush() }
            }
            flush()
        }
        return mesh
    }

    /// How far a tile's road ribbon sits above the road line: farther tiles lift it clear of their coarser ground.
    static func roadLift(_ key: TileKey) -> Double { key.level == 0 ? 0.05 : 0.6 }

    /// Sub-steps between road samples, so tight bends and hairpins stay round.
    static let ribbonSteps = 3

    /// Roads meeting at a junction sit at slightly different heights so they don't flicker where they overlap.
    static func layer(_ road: Road) -> Double { Double(road.id % 5) * 0.012 }

    static func ribbon(_ road: Road, from start: Int, to end: Int, lift: Double, into mesh: inout WorldMesh) {
        let s = road.samples
        let layer = lift + layer(road)
        // The same curve the riders' route follows (`RoadCurve`), so they ride on what's drawn.
        func point(_ i: Int, _ t: Double) -> RoadSample { RoadCurve.point(s, i, t) }
        var previousRow: [UInt32] = []
        var previousLook: (RoadSurface, RoadClass)?
        let steps = (start...end).flatMap { i in (0..<(i == end ? 1 : ribbonSteps)).map { (i, Double($0) / Double(ribbonSteps)) } }
        for step in steps {
            let here = point(step.0, step.1)
            // The tangent from the curve either side, the same whichever tile draws this row, so tiles meet cleanly.
            let next = point(step.0, step.1 + 0.02), back = point(step.0, step.1 - 0.02)
            let dx = next.x - back.x, dy = next.y - back.y, length = max(1e-6, hypot(dx, dy))
            // Right of travel in island coordinates: (dy, -dx).
            let rx = dy / length, ry = -dx / length
            let along = (Double(step.0) + step.1) * Route.spacing
            let surface = road.surface(at: along), drawn = RoadProfile.drawnClass(road, at: along)
            let columns = RoadProfile.blended(road, at: along)
            func row(_ surface: RoadSurface, _ drawn: RoadClass) -> [UInt32] {
                columns.map { column -> UInt32 in
                    let x = here.x + rx * column.offset, y = here.y + ry * column.offset
                    return mesh.vertex(world(x, y, here.elevationM + layer - column.drop), [0, 1, 0],
                                       SIMD2(RoadProfile.packedU(offset: column.offset, surface: surface, roadClass: drawn), Float(along)))
                }
            }
            // Where the surface changes the row is laid twice, so no triangle blends two surfaces' ids.
            if let previousLook, previousLook != (surface, drawn), !previousRow.isEmpty {
                let closing = row(previousLook.0, previousLook.1)
                for c in 0..<(closing.count - 1) {
                    mesh.triangle(previousRow[c], previousRow[c + 1], closing[c + 1])
                    mesh.triangle(previousRow[c], closing[c + 1], closing[c])
                }
                previousRow = []
            }
            previousLook = (surface, drawn)
            let row = row(surface, drawn)
            if !previousRow.isEmpty {
                for c in 0..<(row.count - 1) {
                    let p0 = previousRow[c], p1 = previousRow[c + 1], q0 = row[c], q1 = row[c + 1]
                    mesh.triangle(p0, p1, q1)
                    mesh.triangle(p0, q1, q0)
                }
            }
            previousRow = row
        }
    }
}

nonisolated extension TileKey {
    /// Level 1 tiles next to level 0 still get scenery, in its simpler form.
    var isNear: Bool { level == 1 }
}
