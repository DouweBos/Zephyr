// Ride/World/RegionScenery.swift
// Zephyr
//
// What each of Aeolia's regions grows, placed in its own pattern: marram on the dunes, reed beds in the saltmarsh,
// heather and gorse on the heath, vine rows across the Vineyards, hedged fields on the Downs, scree up the massif.

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    /// A 10 m square of vineyard: four rows 2.5 m apart of vines trained on posts and wires.
    static let vineBlock = makeVineBlock()
    /// The same rows from further off: a leafy hedge along each wire and the posts, a thirtieth the triangles; past
    /// the nearest tiles, the hedges alone.
    static let vineBlockMid = makeVineBlockFar(posts: true)
    static let vineBlockFar = makeVineBlockFar(posts: false)
    /// Reed and marsh grass with a quarter of the blades away from the roads; none in level 1.
    static let tussocksFar: [SceneryMeshes] = [makeTussock(blades: 7, height: 2.1, spread: 1.1),
                                               makeTussock(blades: 3, height: 0.8, spread: 0.6)]

    static func shrub(_ v: Int, _ detail: Detail) -> SceneryMeshes {
        switch detail {
        case .full: shrubs[v]
        case .mid: shrubsMid[v]
        case .far: shrubFar
        }
    }

    static func broadleaf(_ v: Int, _ detail: Detail) -> SceneryMeshes {
        switch detail {
        case .full: broadleaf[v]
        case .mid: broadleafMid[v]
        case .far: broadleafFar
        }
    }

    private static func vine(_ detail: Detail) -> SceneryMeshes {
        switch detail {
        case .full: vineBlock
        case .mid: vineBlockMid
        case .far: vineBlockFar
        }
    }

    private static func tussock(_ variant: Int, _ detail: Detail) -> SceneryMeshes {
        switch detail {
        case .full: tussocks[variant]
        case .mid: tussocksFar[variant]
        case .far: SceneryMeshes()
        }
    }

    private static func makeVineBlockFar(posts: Bool) -> SceneryMeshes {
        var out = SceneryMeshes()
        for row in 0..<4 {
            let z = Float(row) * 2.5 - 3.75
            if posts {
                out.foliage.append(.box([0, 1.1, z], size: [9.6, 0.7, 0.55], uv: [0.6, 0.8]))
                out.trunk.append(.box([0, 0.4, z], size: [9.6, 0.8, 0.06]))
            } else {
                out.foliage.append(.ridge(z: z, length: 9.6, width: 0.7, height: 1.5))
            }
        }
        return out
    }

    /// One mound for a hedge cell's three shrubs, beyond the nearest tiles.
    static let hedgeFar: SceneryMeshes = {
        var out = SceneryMeshes()
        out.foliage.append(.ellipsoid([0, 0.5, 0], radii: [1.1, 1.1, 5.6], rings: 2, segments: 5, uv: [0.5, 0]))
        out.foliage.setHeightUV(tint: 0.45)
        return out
    }()
    /// Still water lying in the marsh, 3–6 m across: a dark mirror the sky shows in.
    static let pools: [SceneryMeshes] = ([3, 4.5, 6] as [Float]).map { r in
        var out = SceneryMeshes()
        out.glass.append(.ellipsoid([0, 0, 0], radii: [r, 0.03, r * 0.65], rings: 3, segments: 14))
        return out
    }
    /// A reed clump (variant 0) and a tussock of marram or marsh grass (variant 1).
    static let tussocks: [SceneryMeshes] = [makeTussock(blades: 26, height: 2.1, spread: 1.1),
                                            makeTussock(blades: 10, height: 0.8, spread: 0.6)]

    /// Rows run along x, 2.5 m apart on the world's 1.25 m offset so blocks join up and the terrain shader's alleys fall
    /// between them: posts every 5 m carrying two wires, and a vine every 1.25 m, its gnarled stem bare under a leafy head.
    private static func makeVineBlock() -> SceneryMeshes {
        var out = SceneryMeshes()
        for row in 0..<4 {
            let z = Float(row) * 2.5 - 3.75
            for post in [-2.5, 2.5] as [Float] {
                out.trunk.append(.box([post, 0.75, z], size: [0.08, 1.7, 0.08]))
            }
            for wire in [0.78, 1.3] as [Float] {
                out.iron.append(.box([0, wire, z], size: [10, 0.012, 0.012]))
            }
            for vine in 0..<8 {
                let x = Float(vine) * 1.25 - 4.375, lean = Float((vine * 5 + row * 3) % 7) / 7 - 0.5
                out.trunk.append(.loft([[x, -0.1, z], [x + lean * 0.08, 0.45, z + lean * 0.05], [x, 0.78, z]],
                                       radii: [[0.045, 0.045], [0.035, 0.035], [0.03, 0.03]], sides: 4))
                out.trunk.append(.loft([[x - 0.45, 0.8, z], [x + 0.45, 0.8, z]], radii: [[0.018, 0.018], [0.018, 0.018]], sides: 3))
                let head = SIMD3<Float>(x + lean * 0.1, 1.12, z)
                out.leaves.append(Leaves.canopy([.init(center: head, radii: [0.48, 0.32, 0.24], tint: 0.6 + lean * 0.4)],
                                                middle: head - [0, 0.2, 0], cardsPerSquareMetre: 8, size: 0.32...0.5,
                                                seed: UInt64(row * 8 + vine + 1)))
            }
        }
        return out
    }

    private static func makeTussock(blades: Int, height: Float, spread: Float) -> SceneryMeshes {
        var out = SceneryMeshes()
        for b in 0..<blades {
            let a = Float(b) * 2.4, r = spread * (0.3 + 0.7 * Float((b * 7) % 5) / 4)
            let foot = SIMD3<Float>(cos(a) * r * 0.3, -0.1, sin(a) * r * 0.3)
            let tip = SIMD3<Float>(cos(a) * r, height * (0.75 + 0.25 * Float((b * 3) % 4) / 3), sin(a) * r)
            out.foliage.append(.loft([foot, (foot + tip) / 2 + [0, 0.1, 0], tip], radii: [[0.05, 0.02], [0.035, 0.015], [0.005, 0.005]],
                                     sides: 3))
        }
        return out
    }

    /// Each region's own pattern across the tile, near tiles only: the far ones carry the woods and the ground's paint.
    static func regions(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        let cell = 10.0, count = Int(key.size / cell)
        for j in 0..<count {
            for i in 0..<count {
                let x = key.minX + (Double(i) + 0.5) * cell, y = key.minY + (Double(j) + 0.5) * cell
                let detail = detail(key, x: x, y: y, map: map)
                guard map.island(x: x, y: y) == nil, (map.nearestRoad(x: x, y: y)?.roadsideM ?? 999) > 9,
                      !inGlade(x: x, y: y), !inTownCore(x: x, y: y), settlement(x: x, y: y) == nil else { continue }
                let h = map.terrain(x: x, y: y)
                // Above the tide: the saltmarsh lies barely a metre up.
                guard h > 0.4, IslandTerrain.waterLevel(x: x, y: y) == nil else { continue }
                let hash = cellHash(i + key.x * count, j + key.y * count)
                if IslandTerrain.cover(.vineyard, x: x, y: y) > 0.55 {
                    vines(x: x, y: y, h: h, map: map, detail: detail, into: &out)
                } else if IslandTerrain.cover(.dunes, x: x, y: y) > 0.5 {
                    scatterTussocks(variant: 1, x: x, y: y, hash: hash, count: 3, map: map, detail: detail, into: &out)
                } else if IslandTerrain.cover(.marsh, x: x, y: y) > 0.5 {
                    marsh(x: x, y: y, hash: hash, map: map, detail: detail, into: &out)
                } else if IslandTerrain.cover(.heath, x: x, y: y) > 0.5 {
                    heath(x: x, y: y, hash: hash, map: map, detail: detail, into: &out)
                } else if IslandTerrain.cover(.fields, x: x, y: y) > 0.5 {
                    hedgedFields(x: x, y: y, hash: hash, map: map, detail: detail, into: &out)
                } else if h > 820, h < 1250 {
                    scree(x: x, y: y, hash: hash, map: map, detail: detail, into: &out)
                }
            }
        }
    }

    /// Whether the generic scatter leaves a spot to `regions`.
    static func regionClaims(x: Double, y: Double, h: Double) -> Bool {
        [Biome.vineyard, .dunes, .marsh, .heath, .fields].contains { IslandTerrain.cover($0, x: x, y: y) > 0.5 }
            && IslandTerrain.forest(x: x, y: y, elevationM: h) < 0.3
    }

    private static func cellHash(_ i: Int, _ j: Int) -> UInt64 {
        var h = UInt64(bitPattern: Int64(i &* 73_856_093 ^ j &* 19_349_663))
        h ^= h >> 29
        h &*= 0xBF58_476D_1CE4_E5B9
        h ^= h >> 32
        return h
    }

    private static func unit(_ hash: UInt64, _ k: Int) -> Double { Double((hash >> UInt64(k * 8)) & 0xFF) / 255 }

    // Blocks of 160 by 120 m, each planted in rows along whichever axis lies nearer its slope's contour, headlands
    // between them and the odd block lying fallow.
    // swiftlint:disable:next function_parameter_count
    private static func vines(x: Double, y: Double, h: Double, map: WorldMap, detail: Detail,
                              into out: inout SceneryMeshes) {
        // The block reaches 5 m from its cell's centre: kept off the verge.
        guard slopeAt(x: x, y: y, h: h, map: map) < 0.3, (map.nearestRoad(x: x, y: y)?.roadsideM ?? 999) > 14 else { return }
        let bx = floor(x / 160), by = floor(y / 120), block = cellHash(Int(bx), Int(by))
        let rx = x - bx * 160, ry = y - by * 120
        guard unit(block, 2) > 0.12, rx > 6, rx < 154, ry > 6, ry < 114 else { return }
        let cx = (bx + 0.5) * 160, cy = (by + 0.5) * 120
        let fall = (x: map.terrain(x: cx + 20, y: cy) - map.terrain(x: cx - 20, y: cy),
                    y: map.terrain(x: cx, y: cy + 20) - map.terrain(x: cx, y: cy - 20))
        // Rows across the fall line: along x where the ground falls north–south.
        let turn: Float = abs(fall.y) >= abs(fall.x) ? 0 : .pi / 2
        out.place(.vineBlock, vine(detail), transform: place(x, y, map.height(x: x, y: y) - 0.15, turn: turn, scale: 1))
    }

    // swiftlint:disable:next function_parameter_count
    // swiftlint:disable:next function_parameter_count
    private static func scatterTussocks(variant: Int, x: Double, y: Double, hash: UInt64, count: Int, map: WorldMap,
                                        detail: Detail, into out: inout SceneryMeshes) {
        for k in 0..<count {
            let px = x + (unit(hash, k) - 0.5) * 9, py = y + (unit(hash, k + 4) - 0.5) * 9
            out.place(.tussock, variant: variant, tussock(variant, detail),
                      transform: place(px, py, map.height(x: px, y: py) - 0.05, turn: Float(unit(hash, k + 2) * 6.28),
                                       scale: Float(0.7 + unit(hash, k + 1) * 0.6)))
        }
    }

    // Pools of still water fringed with reed, reed beds in patches, marsh grass in tussocks everywhere between.
    // swiftlint:disable:next function_parameter_count
    private static func marsh(x: Double, y: Double, hash: UInt64, map: WorldMap, detail: Detail, into out: inout SceneryMeshes) {
        let wet = Noise.fbm(x * 0.02, y * 0.02, octaves: 2, seed: 59), reeds = Noise.fbm(x * 0.012, y * 0.012, octaves: 2, seed: 41)
        if wet > 0.56, unit(hash, 0) < 0.5 {
            let v = Int(unit(hash, 1) * 2.99), ground = map.height(x: x, y: y)
            out.place(.pool, variant: v, pools[v], transform: place(x, y, ground + 0.02, turn: Float(unit(hash, 2) * 6.28), scale: 1))
            scatterTussocks(variant: 0, x: x, y: y, hash: hash >> 3, count: 3, map: map, detail: detail, into: &out)
        } else if reeds > 0.48 || wet > 0.55 {
            scatterTussocks(variant: 0, x: x, y: y, hash: hash, count: 6, map: map, detail: detail, into: &out)
        } else {
            scatterTussocks(variant: 1, x: x, y: y, hash: hash, count: 2, map: map, detail: detail, into: &out)
        }
    }

    // Heather in low mats, gorse bushes and the odd birch, thinning where the woods begin.
    // swiftlint:disable:next function_parameter_count
    private static func heath(x: Double, y: Double, hash: UInt64, map: WorldMap, detail: Detail, into out: inout SceneryMeshes) {
        let roll = unit(hash, 0), px = x + (unit(hash, 1) - 0.5) * 8, py = y + (unit(hash, 2) - 0.5) * 8
        let ground = map.height(x: px, y: py)
        if roll < 0.45 {
            let v = Int(unit(hash, 3) * 2.99)
            out.place(.shrub, variant: v, shrub(v, detail), transform: place(px, py, ground - 0.25, turn: Float(unit(hash, 4) * 6.28),
                                                                       scale: Float(0.3 + unit(hash, 5) * 0.2)))
        } else if roll < 0.6 {
            let v = Int(unit(hash, 3) * 2.99)
            out.place(.shrub, variant: v, shrub(v, detail), transform: place(px, py, ground - 0.3, turn: Float(unit(hash, 4) * 6.28),
                                                                       scale: Float(0.6 + unit(hash, 5) * 0.25)))
        } else if roll < 0.63 {
            out.place(.broadleaf, variant: 2, broadleaf(2, detail), transform: place(px, py, ground - 0.35, turn: Float(unit(hash, 4) * 6.28),
                                                                             scale: Float(0.55 + unit(hash, 5) * 0.2)))
        }
    }

    // Fields of 60–110 m hedged round, a tree standing in the hedge here and there and a gap for the gate.
    // swiftlint:disable:next function_parameter_count
    private static func hedgedFields(x: Double, y: Double, hash: UInt64, map: WorldMap, detail: Detail,
                                     into out: inout SceneryMeshes) {
        let width = 85.0, depth = 65.0
        let fx = x / width + Noise.fbm(x * 0.004, y * 0.004, octaves: 2, seed: 47) * 0.6, fy = y / depth
        let ex = abs(fx - fx.rounded()) * width, ey = abs(fy - fy.rounded()) * depth
        guard min(ex, ey) < 5 else { return }
        let gate = cellHash(Int(fx.rounded()), Int(fy.rounded()))
        guard unit(gate, 0) > 0.08 else { return }
        if detail == .far {
            let px = ex < ey ? x - (fx - fx.rounded()) * width : x, py = ex < ey ? y : y - (fy - fy.rounded()) * depth
            out.append(hedgeFar, transform: place(px, py, map.height(x: px, y: py) - 0.3, turn: ex < ey ? 0 : .pi / 2, scale: 1))
        }
        for k in 0..<3 {
            let along = Double(k) * 3.3 - 3.3
            let px = ex < ey ? x - (fx - fx.rounded()) * width : x + along
            let py = ex < ey ? y + along : y - (fy - fy.rounded()) * depth
            let ground = map.height(x: px, y: py)
            if k == 1, unit(hash, 6) < 0.07 {
                let v = Int(unit(hash, 7) * 2.99)
                out.place(.broadleaf, variant: v, broadleaf(v, detail), transform: place(px, py, ground - 0.35, turn: Float(unit(hash, k) * 6.28),
                                                                                 scale: Float(0.9 + unit(hash, 5) * 0.4)))
            } else {
                let v = (k + Int(unit(hash, 3) * 3)) % shrubs.count
                // Far off, the hedge's mound stands in for its shrubs.
                let model = detail == .far ? SceneryMeshes() : shrub(v, detail)
                out.place(.shrub, variant: v, model, transform: place(px, py, ground - 0.3, turn: Float(unit(hash, k) * 6.28),
                                                                      scale: Float(0.7 + unit(hash, k + 4) * 0.25)))
            }
        }
    }

    // Above the woods: scree fans of small stones on the steep ground, alpine meadow with the odd boulder between.
    // swiftlint:disable:next function_parameter_count
    private static func scree(x: Double, y: Double, hash: UInt64, map: WorldMap, detail: Detail, into out: inout SceneryMeshes) {
        let slope = slopeAt(x: x, y: y, h: map.terrain(x: x, y: y), map: map)
        let fan = Noise.fbm(x * 0.01, y * 0.01, octaves: 2, seed: 53)
        let stones = slope > 0.35 && fan > 0.45 ? 4 : (unit(hash, 0) < 0.08 ? 1 : 0)
        for k in 0..<stones {
            let px = x + (unit(hash, k + 1) - 0.5) * 9, py = y + (unit(hash, k + 4) - 0.5) * 9
            let v = Int(unit(hash, k + 2) * 2.99)
            let size = stones == 1 ? 1.1 + unit(hash, 7) * 0.6 : 0.3 + unit(hash, 7) * 0.35
            guard (map.nearestRoad(x: px, y: py)?.roadsideM ?? .infinity) - rockSpreadM(v) * size > clearM else { continue }
            let model = detail == .full ? rocks[v] : rocksFar[v]
            out.place(.rock, variant: v, model, transform: place(px, py, map.height(x: px, y: py) - 0.2, turn: Float(unit(hash, k) * 6.28),
                                                                 scale: Float(size)))
        }
    }
}
