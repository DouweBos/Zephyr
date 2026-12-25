// Ride/World/RiderBody.swift
// Zephyr
//
// The rider's upper body as one sculpted surface: pelvis, torso, shoulders, arms, neck and head blended smoothly
// (a signed distance field), meshed once with surface nets and split by what covers it: jersey, bibs or skin.

import Foundation
import simd

nonisolated enum RiderBody {
    enum Cover: Int, CaseIterable { case jersey, bibs, skin }

    struct Part {
        let a: SIMD3<Float>, b: SIMD3<Float>, ra: Float, rb: Float
        /// Ellipsoid radii when set: `a` is the centre and `spin` turns the ellipsoid's axes (z along its length).
        var radii: SIMD3<Float>?
        var spin = simd_quatf(angle: 0, axis: [1, 0, 0])
        let cover: (SIMD3<Float>) -> Cover

        static func capsule(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ ra: Float, _ rb: Float,
                            _ cover: @escaping (SIMD3<Float>) -> Cover) -> Part {
            Part(a: a, b: b, ra: ra, rb: rb, cover: cover)
        }

        static func ellipsoid(_ centre: SIMD3<Float>, _ radii: SIMD3<Float>, along: SIMD3<Float> = [0, 0, -1],
                              _ cover: @escaping (SIMD3<Float>) -> Cover) -> Part {
            Part(a: centre, b: .zero, ra: 0, rb: 0, radii: radii, spin: simd_quatf(from: [0, 0, -1], to: simd_normalize(along)),
                 cover: cover)
        }
    }

    /// Meshes per cover, built once and shared by every rider.
    static let meshes: [Cover: WorldMesh] = build(cell: 0.009)

    static func parts() -> [Part] {
        let hip = RiderAvatar.hip, shoulder = RiderAvatar.shoulder, head = RiderAvatar.headCenter
        let pelvis = hip + SIMD3(0, 0.03, 0)
        let spine = simd_normalize(shoulder - pelvis)
        let length = simd_length(shoulder - pelvis)
        let hoods = RiderAvatar.headTop + SIMD3(0, 0.06, -0.19)
        let bibLine = hip.y + 0.06
        let torso: (SIMD3<Float>) -> Cover = { $0.y < bibLine ? .bibs : .jersey }
        let skin: (SIMD3<Float>) -> Cover = { _ in .skin }
        let face: SIMD3<Float> = simd_normalize([0, -0.25, -1])
        var parts: [Part] = [
            // Pelvis, lower back and chest along the spine, so a racing back stays flat instead of stacking lumps.
            .ellipsoid(pelvis, [0.165, 0.12, 0.13], along: spine, torso),
            .ellipsoid(pelvis + spine * length * 0.4, [0.155, 0.105, 0.2], along: spine, torso),
            .ellipsoid(pelvis + spine * length * 0.74, [0.19, 0.115, 0.17], along: spine, torso),
            .ellipsoid(shoulder + SIMD3(0, 0.0, 0.02), [0.2, 0.075, 0.08], along: spine, torso),
            .capsule(shoulder + SIMD3(0, 0.03, -0.04), head + SIMD3(0, -0.05, 0.035), 0.05, 0.042, skin),
            .ellipsoid(head, [0.077, 0.1, 0.098], along: face, skin),
            // Jaw and chin, then the nose and ears.
            .ellipsoid(head + SIMD3(0, -0.05, -0.045), [0.058, 0.048, 0.058], along: face, skin),
            .ellipsoid(head + SIMD3(0, -0.005, -0.1), [0.012, 0.022, 0.018], along: face, skin)
        ]
        for side: Float in [-1, 1] {
            parts.append(.ellipsoid(head + SIMD3(side * 0.074, -0.005, 0.01), [0.012, 0.028, 0.02], skin))
            let s = shoulder + SIMD3(side * 0.19, -0.02, 0.02)
            let hand = hoods + SIMD3(side * 0.205, 0, 0)
            let elbow = s + (hand - s) * 0.5 + SIMD3(side * 0.04, -0.03, 0.075)
            let sleeve = s + (elbow - s) * 0.62
            let sleeved: (SIMD3<Float>) -> Cover = { p in simd_dot(p - sleeve, elbow - s) > 0 ? .skin : .jersey }
            parts += [
                .ellipsoid(s, [0.072, 0.066, 0.07], { _ in .jersey }),
                .capsule(s, elbow, 0.056, 0.041, sleeved),
                .capsule(elbow, hand + (elbow - hand) * 0.1, 0.04, 0.028, skin),
                .ellipsoid(hand + SIMD3(0, 0.008, -0.012), [0.033, 0.027, 0.052], skin)
            ]
        }
        return parts
    }

    static func distance(_ p: SIMD3<Float>, to part: Part) -> Float {
        if let r = part.radii {
            let q = part.spin.inverse.act(p - part.a)
            let k0 = simd_length(q / r), k1 = simd_length(q / (r * r))
            return k1 > 0 ? k0 * (k0 - 1) / k1 : -r.min()
        }
        let pa = p - part.a, ba = part.b - part.a
        let h = min(1, max(0, simd_dot(pa, ba) / simd_dot(ba, ba)))
        return simd_length(pa - ba * h) - (part.ra + (part.rb - part.ra) * h)
    }

    static func smoothMin(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k * 0.25
    }

    static func build(cell: Float) -> [Cover: WorldMesh] {
        let parts = parts()
        let field: (SIMD3<Float>) -> Float = { p in
            parts.reduce(Float.greatestFiniteMagnitude) { smoothMin($0, distance(p, to: $1), 0.05) }
        }
        let net = SurfaceNets.mesh(min: [-0.34, 0.82, -0.8], max: [0.34, 1.72, 0.45], cell: cell, field: field)
        var out: [Cover: WorldMesh] = [:]
        for t in stride(from: 0, to: net.indices.count, by: 3) {
            let ids = (0..<3).map { Int(net.indices[t + $0]) }
            let centre = (net.positions[ids[0]] + net.positions[ids[1]] + net.positions[ids[2]]) / 3
            guard let nearest = parts.min(by: { distance(centre, to: $0) < distance(centre, to: $1) }) else { continue }
            let cover = nearest.cover(centre)
            var mesh = out[cover] ?? WorldMesh()
            let v = ids.map { mesh.vertex(net.positions[$0], net.normals[$0]) }
            mesh.triangle(v[0], v[1], v[2])
            out[cover] = mesh
        }
        return out
    }
}

/// Meshes the zero surface of a distance field: one vertex per cell the surface crosses, at the mean of its edge
/// crossings, joined across every grid edge that changes sign. Normals come from the field's gradient, so it's smooth.
nonisolated enum SurfaceNets {
    struct Net {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
    }

    /// The field sampled on a grid of `cell`-sized steps from `lo`.
    struct Grid {
        let lo: SIMD3<Float>, cell: Float, n: SIMD3<Int>
        var values: [Float]

        func index(_ i: Int, _ j: Int, _ k: Int) -> Int { i + n.x * (j + n.y * k) }
        func point(_ i: Int, _ j: Int, _ k: Int) -> SIMD3<Float> { lo + SIMD3(Float(i), Float(j), Float(k)) * cell }
        func inside(_ i: Int, _ j: Int, _ k: Int) -> Bool { values[index(i, j, k)] < 0 }
    }

    static let corners: [SIMD3<Int>] = (0..<8).map { SIMD3($0 & 1, ($0 >> 1) & 1, ($0 >> 2) & 1) }
    static let edges: [(Int, Int)] = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]

    static func mesh(min lo: SIMD3<Float>, max hi: SIMD3<Float>, cell: Float, field: (SIMD3<Float>) -> Float) -> Net {
        let n = SIMD3<Int>(((hi - lo) / cell).rounded(.up)) &+ 1
        var grid = Grid(lo: lo, cell: cell, n: n, values: [Float](repeating: 0, count: n.x * n.y * n.z))
        for k in 0..<n.z {
            for j in 0..<n.y {
                for i in 0..<n.x { grid.values[grid.index(i, j, k)] = field(grid.point(i, j, k)) }
            }
        }
        var net = Net()
        let vertexAt = vertices(grid, field: field, into: &net)
        join(grid, vertexAt: vertexAt, into: &net)
        return net
    }

    /// A vertex in each cell the surface crosses; returns each cell's vertex index, or -1.
    static func vertices(_ grid: Grid, field: (SIMD3<Float>) -> Float, into net: inout Net) -> [Int32] {
        let n = grid.n
        var vertexAt = [Int32](repeating: -1, count: n.x * n.y * n.z)
        for k in 0..<(n.z - 1) {
            for j in 0..<(n.y - 1) {
                for i in 0..<(n.x - 1) {
                    let v = corners.map { grid.values[grid.index(i + $0.x, j + $0.y, k + $0.z)] }
                    let inside = v.filter { $0 < 0 }.count
                    guard inside > 0, inside < 8 else { continue }
                    var sum = SIMD3<Float>.zero, count: Float = 0
                    for (a, b) in edges where (v[a] < 0) != (v[b] < 0) {
                        let pa = grid.point(i + corners[a].x, j + corners[a].y, k + corners[a].z)
                        let pb = grid.point(i + corners[b].x, j + corners[b].y, k + corners[b].z)
                        sum += pa + (pb - pa) * (v[a] / (v[a] - v[b]))
                        count += 1
                    }
                    let p = sum / count, e = grid.cell * 0.5
                    let gradient = SIMD3(field(p + [e, 0, 0]) - field(p - [e, 0, 0]), field(p + [0, e, 0]) - field(p - [0, e, 0]),
                                         field(p + [0, 0, e]) - field(p - [0, 0, e]))
                    vertexAt[grid.index(i, j, k)] = Int32(net.positions.count)
                    net.positions.append(p)
                    net.normals.append(simd_normalize(gradient))
                }
            }
        }
        return vertexAt
    }

    /// A quad across every grid edge that changes sign, joining the four cells round it, facing out.
    static func join(_ grid: Grid, vertexAt: [Int32], into net: inout Net) {
        func quad(_ cells: [SIMD3<Int>]) {
            let ids = cells.map { vertexAt[grid.index($0.x, $0.y, $0.z)] }
            guard ids.allSatisfy({ $0 >= 0 }) else { return }
            for tri in [[0, 1, 2], [0, 2, 3]] {
                let a = UInt32(ids[tri[0]])
                var b = UInt32(ids[tri[1]]), c = UInt32(ids[tri[2]])
                let pa = net.positions[Int(a)], pb = net.positions[Int(b)], pc = net.positions[Int(c)]
                let outward = net.normals[Int(a)] + net.normals[Int(b)] + net.normals[Int(c)]
                if simd_dot(simd_cross(pb - pa, pc - pa), outward) < 0 { swap(&b, &c) }
                net.indices += [a, b, c]
            }
        }
        let n = grid.n
        for k in 1..<(n.z - 1) {
            for j in 1..<(n.y - 1) {
                for i in 1..<(n.x - 1) {
                    let here = grid.inside(i, j, k)
                    if here != grid.inside(i + 1, j, k) { quad([[i, j - 1, k - 1], [i, j, k - 1], [i, j, k], [i, j - 1, k]]) }
                    if here != grid.inside(i, j + 1, k) { quad([[i - 1, j, k - 1], [i, j, k - 1], [i, j, k], [i - 1, j, k]]) }
                    if here != grid.inside(i, j, k + 1) { quad([[i - 1, j - 1, k], [i, j - 1, k], [i, j, k], [i - 1, j, k]]) }
                }
            }
        }
    }
}
