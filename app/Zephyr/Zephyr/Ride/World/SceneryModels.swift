// Ride/World/SceneryModels.swift
// Zephyr
//
// The scenery's models, built once from smooth shapes: lumpy canopies, tiered conifers, poplars, rocks, houses
// and a lighthouse. Each comes near (detailed) and, for the trees, far (a few dozen triangles).

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    static let broadleaf: [SceneryMeshes] = (0..<3).map { broadleafTree(variant: $0, detailed: true) }
    static let broadleafFar = broadleafTree(variant: 0, detailed: false)
    static let shrubs: [SceneryMeshes] = (0..<3).map { shrub($0) }
    static let conifers: [SceneryMeshes] = (0..<2).map { coniferTree(variant: $0, detailed: true) }
    static let coniferFar = coniferTree(variant: 0, detailed: false)
    static let poplar = poplarTree(detailed: true)
    static let poplarFar = poplarTree(detailed: false)
    /// Trees in the nearest tiles but away from every road: a fifth of the leaf cards, each twice the size, over coarser
    /// masses, so the woods keep their ragged edge at a seventh the triangles.
    static let broadleafMid: [SceneryMeshes] = (0..<3).map { broadleafTree(variant: $0, detailed: true, cards: midCards) }
    static let conifersMid: [SceneryMeshes] = (0..<2).map { coniferTree(variant: $0, detailed: true, cards: midCards) }
    static let poplarMid = poplarTree(detailed: true, cards: midCards)
    static let midCards: Float = 0.2
    static let shrubsMid: [SceneryMeshes] = (0..<3).map { shrub($0, cards: midCards) }
    /// A shrub from beyond the nearest tiles: one leafy mound.
    static let shrubFar: SceneryMeshes = {
        var out = SceneryMeshes()
        out.foliage.append(.ellipsoid([0, 0.6, 0], radii: [1.6, 1.0, 1.4], rings: 2, segments: 5, uv: [0.5, 0]))
        out.foliage.setHeightUV(tint: 0.45)
        return out
    }()
    static let rocks: [SceneryMeshes] = (0..<3).map { rock($0) }
    static let rocksFar: [SceneryMeshes] = (0..<3).map { rock($0, detailed: false) }
    static let houseStyles: [HouseStyle] = [
        .init(width: 7, length: 10, height: 5.2),
        .init(width: 8, length: 7, height: 6, pitch: 0.5, shutters: true),
        .init(width: 6.5, length: 12, height: 3.4, pitch: 0.6),
        .init(width: 7.5, length: 9, height: 5.8, pitch: 0.4, shutters: true),
        // Cottages: one storey under a steep roof.
        .init(width: 6, length: 9, height: 3.1, pitch: 0.75),
        // A harbour warehouse: long, tall, a low roof.
        .init(width: 12, length: 16, height: 9.2, pitch: 0.3)
    ]
    /// The detached styles, then the narrow terraced town houses (TownHouseModel).
    static let houses: [SceneryMeshes] = houseStyles.map(house) + townHouseModels
    static let cottages = [2, 4]
    static let warehouse = 5
    static let townHouses = Array(houseStyles.count..<(houseStyles.count + townHouseStyles.count))
    static let windmill = makeWindmill()
    static let lighthouse = makeLighthouse()

    /// Lumps on a canopy or rock: a few crossing waves over the unit sphere.
    static func lumps(seed: Float, amount: Float) -> (SIMD3<Float>) -> Float {
        { u in
            amount * (sin(u.x * 7 + seed) * sin(u.y * 6 + seed * 1.7) * sin(u.z * 8 + seed * 0.6)
                + 0.5 * sin(u.x * 15 + seed * 2.3) * sin(u.z * 13 + seed))
        }
    }

    /// Cards cover about the same canopy at any `cards` share: fewer of them, each larger.
    static func cardSize(_ size: ClosedRange<Float>, _ cards: Float) -> ClosedRange<Float> {
        let grow = 1 / cards.squareRoot()
        return (size.lowerBound * grow)...(size.upperBound * grow)
    }

    static func broadleafTree(variant: Int, detailed: Bool, cards: Float = 1) -> SceneryMeshes {
        var out = SceneryMeshes()
        let v = Float(variant)
        let trunkTop: Float = 3.4 + v * 0.4
        out.trunk.append(.loft([[0, -0.6, 0], [0.05, trunkTop * 0.6, 0], [0.12, trunkTop, 0.05]],
                               radii: [[0.32, 0.32], [0.24, 0.24], [0.16, 0.16]], sides: detailed ? 8 : 3))
        guard detailed else {
            out.foliage.append(.ellipsoid([0, trunkTop + 2.6, 0], radii: [3.2, 3, 3.2], rings: 3, segments: 6,
                                          uv: [0.5, 0]))
            out.foliage.setHeightUV(tint: 0.5)
            return out
        }
        out.trunk.append(.tube([0.05, trunkTop * 0.7, 0], [1.4, trunkTop + 1.2, 0.4], radius: 0.1, sides: 5))
        out.trunk.append(.tube([0.05, trunkTop * 0.8, 0], [-1.1, trunkTop + 1.5, -0.6], radius: 0.09, sides: 5))
        struct Blob {
            let center: SIMD3<Float>, radii: SIMD3<Float>, tint: Float
            init(_ center: SIMD3<Float>, _ radii: SIMD3<Float>, _ tint: Float) {
                self.center = center
                self.radii = radii
                self.tint = tint
            }
        }
        let blobs: [Blob] = [
            Blob([0, trunkTop + 2.8, 0], [3.1, 2.6, 3.0], 0.55),
            Blob([1.7, trunkTop + 1.8, 0.8], [2.1, 1.8, 2.0], 0.35),
            Blob([-1.6, trunkTop + 2.0, -0.7], [2.2, 1.9, 2.1], 0.7),
            Blob([0.4, trunkTop + 4.3, -0.4], [2.0, 1.7, 2.0], 0.9),
            Blob([-0.6, trunkTop + 1.6, 1.6], [1.8, 1.5, 1.8], 0.25)
        ]
        // A darker inner mass gives the canopy body and its shadow; the leaf cards over it give the edge and light.
        for (k, blob) in blobs.enumerated() {
            out.foliage.append(.ellipsoid(blob.center, radii: blob.radii * (0.7 + v * 0.04), rings: cards < 1 ? 4 : 7,
                                          segments: cards < 1 ? 6 : 10,
                                          uv: [0, 0], displace: lumps(seed: Float(k) * 1.9 + v * 3.1, amount: 0.25)))
        }
        out.foliage.setHeightUV(tint: 0)
        let lobes = blobs.map { Leaves.Lobe(center: $0.center, radii: $0.radii * (1 + v * 0.06), tint: $0.tint) }
        out.leaves = Leaves.canopy(lobes, middle: [0, trunkTop + 2.4, 0], cardsPerSquareMetre: 0.69 * cards,
                                   size: cardSize(1.4...2.2, cards), seed: 11 + UInt64(variant))
        return out
    }

    /// Undergrowth: a low, leafy mound with no trunk.
    static func shrub(_ variant: Int, cards: Float = 1) -> SceneryMeshes {
        var out = SceneryMeshes()
        let v = Float(variant)
        let lobes: [Leaves.Lobe] = [
            .init(center: [0, 0.6, 0], radii: [1.5 + v * 0.3, 1.0, 1.3], tint: 0.4),
            .init(center: [1.0 + v * 0.2, 0.5, 0.5], radii: [1.0, 0.8, 1.0], tint: 0.6),
            .init(center: [-0.9, 0.7 + v * 0.2, -0.4], radii: [1.1, 0.9, 1.0], tint: 0.25)
        ]
        for lobe in lobes {
            out.foliage.append(.ellipsoid(lobe.center, radii: lobe.radii * 0.75, rings: cards < 1 ? 3 : 5, segments: cards < 1 ? 5 : 7,
                                          uv: [0, 0]))
        }
        out.foliage.setHeightUV(tint: 0)
        out.leaves = Leaves.canopy(lobes, middle: [0, 0.3, 0], cardsPerSquareMetre: 1.47 * cards, size: cardSize(0.8...1.3, cards),
                                   seed: 31 + UInt64(variant))
        return out
    }

    static func coniferTree(variant: Int, detailed: Bool, cards: Float = 1) -> SceneryMeshes {
        var out = SceneryMeshes()
        let height: Float = 13 + Float(variant) * 3
        out.trunk.append(.tube([0, -0.6, 0], [0, 2.2, 0], radius: 0.25, sides: detailed ? 6 : 3))
        let tiers = detailed ? 6 : 1
        var path: [SIMD3<Float>] = detailed ? [[0, 1.4, 0]] : [], radii: [SIMD2<Float>] = detailed ? [[0.4, 0.4]] : []
        if detailed {
            for t in 0..<tiers {
                let f = Float(t) / Float(tiers)
                let base = 1.8 + f * (height - 3), r = 2.9 * (1 - f * 0.85)
                path += [[0, base, 0], [0, base + 0.5, 0], [0, base + (height - 3) / Float(tiers), 0]]
                radii += [[r, r], [r * 0.82, r * 0.82], [r * 0.38, r * 0.38]]
            }
        } else {
            path += [[0, 2, 0]]
            radii += [[2.9, 2.9]]
        }
        path.append([0, height + (detailed ? 0.8 : 0.5), 0])
        radii.append([0.02, 0.02])
        var crown = WorldMesh.loft(path, radii: radii, sides: detailed ? (cards < 1 ? 6 : 10) : 5, up: [0, 0, 1])
        crown.setHeightUV(tint: 0.35 + Float(variant) * 0.3)
        guard detailed else {
            out.conifer.append(crown)
            return out
        }
        // A slimmer solid core, with drooping sprigs of needles round each tier.
        out.conifer.append(crown.transformed(simd_float4x4(diagonal: [0.8, 1, 0.8, 1]), offset: .zero))
        let lobes = (0..<tiers).map { t -> Leaves.Lobe in
            let f = Float(t) / Float(tiers), r = 2.9 * (1 - f * 0.85)
            return .init(center: [0, 2.2 + f * (height - 3), 0], radii: [r, 1.1 - f * 0.4, r], tint: 0.3 + f * 0.5)
        }
        out.needles = Leaves.canopy(lobes, middle: [0, height * 0.45, 0], cardsPerSquareMetre: 0.74 * cards,
                                    size: cardSize(1.2...1.9, cards), seed: 41 + UInt64(variant))
        return out
    }

    static func poplarTree(detailed: Bool, cards: Float = 1) -> SceneryMeshes {
        var out = SceneryMeshes()
        out.trunk.append(.tube([0, -0.6, 0], [0, detailed ? 5 : 3, 0], radius: 0.22, sides: detailed ? 6 : 4))
        guard detailed else {
            out.foliage.append(.ellipsoid([0, 9, 0], radii: [1.6, 7.5, 1.6], rings: 4, segments: 5, uv: [0.75, 0]))
            out.foliage.setHeightUV(tint: 0.7)
            return out
        }
        out.foliage.append(.ellipsoid([0, 10, 0], radii: [1.1, 5.8, 1.1], rings: cards < 1 ? 6 : 10, segments: cards < 1 ? 6 : 8,
                                      uv: [0, 0],
                                      displace: lumps(seed: 4.2, amount: 0.22)))
        out.foliage.setHeightUV(tint: 0)
        // A second, squatter lobe clothes the crown's narrow foot.
        out.leaves = Leaves.canopy([.init(center: [0, 9, 0], radii: [1.7, 7.6, 1.7], tint: 0.7),
                                    .init(center: [0, 5.6, 0], radii: [1.5, 2.4, 1.5], tint: 0.45)], middle: [0, 9, 0],
                                   cardsPerSquareMetre: 1.1 * cards, size: cardSize(1.2...1.9, cards), seed: 5)
        return out
    }

    /// How far a boulder reaches from its centre at scale 1, its lumps included.
    static func rockSpreadM(_ variant: Int) -> Double { 1.65 + Double(variant) * 0.3 }

    static func rock(_ variant: Int, detailed: Bool = true) -> SceneryMeshes {
        var out = SceneryMeshes()
        let v = Float(variant)
        out.rock.append(.ellipsoid([0, 0.2, 0], radii: [1.4 + v * 0.3, 0.9 + v * 0.2, 1.1], rings: detailed ? 6 : 3,
                                   segments: detailed ? 9 : 5,
                                   displace: lumps(seed: v * 2.7 + 1, amount: 0.22)))
        return out
    }

    /// A slim iron post with an arm reaching over the kerb and a lantern; built facing +x, toward the road.
    static let lampPost: SceneryMeshes = {
        var out = SceneryMeshes()
        out.iron.append(.loft([[0, -0.3, 0], [0, 0.5, 0], [0, 4.6, 0]], radii: [[0.11, 0.11], [0.07, 0.07], [0.05, 0.05]], sides: 8))
        out.iron.append(.loft([[0, 4.5, 0], [0.5, 4.8, 0], [1.5, 4.85, 0]], radii: [[0.035, 0.035], [0.035, 0.035], [0.03, 0.03]],
                              sides: 6))
        out.iron.append(.loft([[1.5, 4.9, 0], [1.5, 4.6, 0]], radii: [[0.06, 0.06], [0.17, 0.17]], sides: 8))
        out.wall.append(.ellipsoid([1.5, 4.6, 0], radii: [0.15, 0.06, 0.15], rings: 4, segments: 8))
        return out
    }()

    /// One 5 m bay of the boardwalk's rail: a post standing in the marsh at each end, a top rail and a mid rail; along +x.
    static let railing: SceneryMeshes = {
        var out = SceneryMeshes()
        for x: Float in [-2.5, 0] {
            out.trunk.append(.box([x, 0.05, 0], size: [0.14, 1.9, 0.14]))
        }
        out.trunk.append(.box([0, 1.0, 0], size: [5.0, 0.1, 0.08]))
        out.trunk.append(.box([0, 0.55, 0], size: [5.0, 0.07, 0.05]))
        return out
    }()

    /// A low dry-stone wall along the road, 9 m of it: three courses of flat, uneven stones laid breaking joint.
    static let stoneWall: SceneryMeshes = {
        var out = SceneryMeshes()
        for course in 0..<3 {
            let c = Float(course), shift = Float(course % 2) * 0.24
            var x: Float = -4.4 + shift
            var k = 0
            while x < 4.4 {
                let seed = Float(k * 7 + course * 31), wobble = sin(seed * 1.3) * 0.5 + 0.5
                let half = 0.17 + 0.1 * wobble - c * 0.015
                let y = c * 0.2 + 0.1 + sin(seed * 2.1) * 0.015
                out.rock.append(.ellipsoid([x + half, y, sin(seed * 0.7) * 0.03],
                                           radii: [half, 0.1 + 0.02 * sin(seed * 3.1), 0.24 - c * 0.03],
                                           rings: 3, segments: 5, displace: lumps(seed: seed * 0.37 + 1, amount: 0.07)))
                x += half * 2 + 0.02
                k += 1
            }
        }
        return out
    }()

    static func makeLighthouse() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.wall.append(.loft([[0, -0.5, 0], [0, 7, 0]], radii: [[2.6, 2.6], [2.3, 2.3]], sides: 16))
        out.roof.append(.loft([[0, 7, 0], [0, 12, 0]], radii: [[2.3, 2.3], [2.05, 2.05]], sides: 16))
        out.wall.append(.loft([[0, 12, 0], [0, 19, 0]], radii: [[2.05, 2.05], [1.7, 1.7]], sides: 16))
        out.wall.append(.loft([[0, 19, 0], [0, 19.4, 0]], radii: [[2.4, 2.4], [2.4, 2.4]], sides: 16))
        out.rock.append(.loft([[0, 19.4, 0], [0, 21.6, 0]], radii: [[1.3, 1.3], [1.3, 1.3]], sides: 12))
        out.roof.append(.loft([[0, 21.6, 0], [0, 22, 0], [0, 23.6, 0]], radii: [[1.6, 1.6], [1.5, 1.5], [0.1, 0.1]], sides: 12))
        return out
    }
}

nonisolated extension WorldMesh {
    /// uv for foliage: x the tint (kept per vertex when nil), y the height up the shape, 0 at its foot and 1 at its top.
    mutating func setHeightUV(tint: Float?) {
        guard let low = positions.map(\.y).min(), let high = positions.map(\.y).max(), high > low else { return }
        for i in positions.indices {
            uvs[i] = SIMD2(tint ?? uvs[i].x, (positions[i].y - low) / (high - low))
        }
    }

    func transformed(_ rotation: simd_float4x4, offset: SIMD3<Float>) -> WorldMesh {
        var m = rotation
        m.columns.3 = SIMD4(offset, 1)
        var out = WorldMesh()
        out.append(self, transform: m)
        return out
    }
}
