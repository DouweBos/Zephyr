// Ride/WorldScenery.swift
// Zephyr
//
// What stands beside the road, placed from the route's seed: trees, conifers, rocks, farmhouses, villages and fences.
// Low-poly shapes built in code; how much of each depends on the route's style.

import Foundation
import simd
import ZephyrKit

enum WorldScenery {
    /// Chances per 10 m of road, per side.
    struct Density {
        let tree: Double, conifer: Double, rock: Double, house: Double, fence: Double
    }

    static func density(_ style: RouteStyle) -> Density {
        switch style {
        case .flats: Density(tree: 0.10, conifer: 0, rock: 0, house: 0.012, fence: 0.5)
        case .coast: Density(tree: 0.05, conifer: 0.02, rock: 0.06, house: 0.01, fence: 0.1)
        case .hills: Density(tree: 0.22, conifer: 0.08, rock: 0.03, house: 0.008, fence: 0.15)
        case .alpine: Density(tree: 0.02, conifer: 0.25, rock: 0.12, house: 0.004, fence: 0)
        }
    }

    // swiftlint:disable:next function_parameter_count
    static func place(at index: Int, frame: WorldFrame, center: SIMD3<Float>, right: SIMD3<Float>, water: Float,
                      rng: inout SeededRandom, into chunk: inout ChunkGeometry) {
        let density = density(frame.route.style)
        let forward = SIMD3<Float>(right.z, 0, -right.x)
        for side: Float in [-1, 1] {
            // The coast's sea side keeps only the odd rock above the waterline.
            let seaSide = water > -100 && side < 0
            func spot(_ near: Float, _ far: Float) -> SIMD3<Float>? {
                let l = side * Float.random(in: near...far, using: &rng)
                let along = Float.random(in: 0...10, using: &rng)
                var p = center + right * l + forward * along
                p.y = WorldGeometry.groundHeight(frame: frame, index: index, lateral: l, waterLevel: water)
                return p.y > water + 1 ? p : nil
            }
            if !seaSide, Double.random(in: 0...1, using: &rng) < density.tree, let p = spot(9, 150) {
                tree(at: p, scale: Float.random(in: 0.8...1.5, using: &rng), into: &chunk)
            }
            if !seaSide, Double.random(in: 0...1, using: &rng) < density.conifer, let p = spot(9, 200) {
                conifer(at: p, scale: Float.random(in: 0.8...1.7, using: &rng), into: &chunk)
            }
            if Double.random(in: 0...1, using: &rng) < density.rock, let p = spot(7, 120) {
                rock(at: p, scale: Float.random(in: 0.6...3, using: &rng), seed: rng.next(), into: &chunk)
            }
            if !seaSide, Double.random(in: 0...1, using: &rng) < density.house, let p = spot(14, 40) {
                // Houses come in small clusters, facing the road.
                for k in 0..<Int.random(in: 1...4, using: &rng) {
                    var q = p + forward * Float(k) * 14 + right * side * Float.random(in: 0...8, using: &rng)
                    q.y = p.y
                    house(at: q, facing: -right * side, size: Float.random(in: 0.8...1.3, using: &rng), into: &chunk)
                }
            }
            if !seaSide, Double.random(in: 0...1, using: &rng) < density.fence {
                var post = center + right * side * 6.5
                post.y = WorldGeometry.groundHeight(frame: frame, index: index, lateral: side * 6.5, waterLevel: water)
                chunk.add(.trunk) { box(&$0, center: post + SIMD3(0, 0.5, 0), size: SIMD3(0.12, 1, 0.12), forward: forward) }
                chunk.add(.trunk) { box(&$0, center: post + SIMD3(0, 0.8, 0) + forward * 5, size: SIMD3(0.06, 0.08, 10), forward: forward) }
            }
        }
    }

    static func tree(at p: SIMD3<Float>, scale s: Float, into chunk: inout ChunkGeometry) {
        chunk.add(.trunk) { prism(&$0, base: p, top: p + SIMD3(0, 2.2 * s, 0), radius: 0.18 * s, sides: 5) }
        chunk.add(.foliage) { blob(&$0, center: p + SIMD3(0, 3.6 * s, 0), radius: 1.9 * s) }
    }

    static func conifer(at p: SIMD3<Float>, scale s: Float, into chunk: inout ChunkGeometry) {
        chunk.add(.trunk) { prism(&$0, base: p, top: p + SIMD3(0, 1.2 * s, 0), radius: 0.2 * s, sides: 5) }
        chunk.add(.conifer) { mesh in
            for (k, width) in [Float(2.2), 1.7, 1.1].enumerated() {
                let base = p + SIMD3(0, (1 + Float(k) * 1.6) * s, 0)
                cone(&mesh, base: base, height: 2.8 * s, radius: width * s, sides: 7)
            }
        }
    }

    static func rock(at p: SIMD3<Float>, scale s: Float, seed: UInt64, into chunk: inout ChunkGeometry) {
        var rng = SeededRandom(seed: seed)
        let squash = SIMD3<Float>(Float.random(in: 0.8...1.4, using: &rng), Float.random(in: 0.4...0.8, using: &rng),
                                  Float.random(in: 0.8...1.4, using: &rng))
        chunk.add(.rock) { blob(&$0, center: p + SIMD3(0, 0.3 * s, 0), radius: s, stretch: squash) }
    }

    static func house(at p: SIMD3<Float>, facing: SIMD3<Float>, size s: Float, into chunk: inout ChunkGeometry) {
        let width: Float = 7 * s, depth: Float = 9 * s, wall: Float = 3.2 * s
        chunk.add(.wall) { box(&$0, center: p + SIMD3(0, wall / 2 - 0.5, 0), size: SIMD3(width, wall + 1, depth), forward: facing) }
        chunk.add(.roof) { mesh in
            // A gable roof: two slopes meeting along the house's length, and the two end triangles.
            let side = SIMD3<Float>(facing.z, 0, -facing.x)
            let eaves = p + SIMD3(0, wall, 0), ridge = p + SIMD3(0, wall + 2.6 * s, 0)
            let halfW = side * (width / 2 + 0.4), halfD = facing * (depth / 2 + 0.4)
            let center = p + SIMD3(0, wall, 0)
            mesh.face(eaves + halfW - halfD, eaves + halfW + halfD, ridge + halfD, outwardFrom: center)
            mesh.face(eaves + halfW - halfD, ridge + halfD, ridge - halfD, outwardFrom: center)
            mesh.face(eaves - halfW - halfD, ridge - halfD, ridge + halfD, outwardFrom: center)
            mesh.face(eaves - halfW - halfD, ridge + halfD, eaves - halfW + halfD, outwardFrom: center)
            mesh.face(eaves + halfW + halfD, eaves - halfW + halfD, ridge + halfD, outwardFrom: center)
            mesh.face(eaves + halfW - halfD, ridge - halfD, eaves - halfW - halfD, outwardFrom: center)
        }
    }

    // MARK: - Shapes

    /// An oriented box; `forward` sets its z axis on the ground plane.
    static func box(_ mesh: inout MeshData, center c: SIMD3<Float>, size: SIMD3<Float>, forward: SIMD3<Float>) {
        let z = simd_normalize(SIMD3(forward.x, 0, forward.z)), x = SIMD3<Float>(-z.z, 0, z.x), y = SIMD3<Float>(0, 1, 0)
        let h = size / 2
        func v(_ sx: Float, _ sy: Float, _ sz: Float) -> SIMD3<Float> { c + x * (sx * h.x) + y * (sy * h.y) + z * (sz * h.z) }
        let faces: [[SIMD3<Float>]] = [
            [v(-1, -1, 1), v(1, -1, 1), v(1, 1, 1), v(-1, 1, 1)], [v(1, -1, -1), v(-1, -1, -1), v(-1, 1, -1), v(1, 1, -1)],
            [v(1, -1, 1), v(1, -1, -1), v(1, 1, -1), v(1, 1, 1)], [v(-1, -1, -1), v(-1, -1, 1), v(-1, 1, 1), v(-1, 1, -1)],
            [v(-1, 1, 1), v(1, 1, 1), v(1, 1, -1), v(-1, 1, -1)]
        ]
        for f in faces {
            mesh.face(f[0], f[1], f[2], outwardFrom: c)
            mesh.face(f[0], f[2], f[3], outwardFrom: c)
        }
    }

    static func prism(_ mesh: inout MeshData, base: SIMD3<Float>, top: SIMD3<Float>, radius: Float, sides: Int) {
        let mid = (base + top) / 2
        for k in 0..<sides {
            let a0 = Float(k) / Float(sides) * 2 * .pi, a1 = Float(k + 1) / Float(sides) * 2 * .pi
            let o0 = SIMD3(cos(a0), 0, sin(a0)) * radius, o1 = SIMD3(cos(a1), 0, sin(a1)) * radius
            mesh.face(base + o0, base + o1, top + o1, outwardFrom: mid)
            mesh.face(base + o0, top + o1, top + o0, outwardFrom: mid)
        }
    }

    static func cone(_ mesh: inout MeshData, base: SIMD3<Float>, height: Float, radius: Float, sides: Int) {
        let apex = base + SIMD3(0, height, 0), mid = base + SIMD3(0, height / 3, 0)
        for k in 0..<sides {
            let a0 = Float(k) / Float(sides) * 2 * .pi, a1 = Float(k + 1) / Float(sides) * 2 * .pi
            let p0 = base + SIMD3(cos(a0), 0, sin(a0)) * radius, p1 = base + SIMD3(cos(a1), 0, sin(a1)) * radius
            mesh.face(p0, p1, apex, outwardFrom: mid)
            mesh.face(p0, p1, base, outwardFrom: apex)
        }
    }

    /// A low-poly sphere (an icosahedron), optionally stretched: foliage and rocks.
    static func blob(_ mesh: inout MeshData, center c: SIMD3<Float>, radius r: Float, stretch: SIMD3<Float> = .one) {
        let t: Float = (1 + sqrt(5)) / 2
        let raw: [SIMD3<Float>] = [
            [-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t],
            [0, -1, -t], [0, 1, -t], [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]
        ]
        let v = raw.map { c + simd_normalize($0) * r * stretch }
        let faces = [
            (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6),
            (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10),
            (8, 6, 7), (9, 8, 1)
        ]
        for (a, b, d) in faces { mesh.face(v[a], v[b], v[d], outwardFrom: c) }
    }
}
