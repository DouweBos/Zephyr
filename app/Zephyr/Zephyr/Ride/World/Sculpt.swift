// Ride/World/Sculpt.swift
// Zephyr
//
// Sculpting with signed distance fields: shapes blended smoothly or carved away, meshed with surface nets and split by
// what covers each part. Sampling runs in parallel and only near shapes, so millimetre cells stay quick.

import Dispatch
import simd

nonisolated enum SculptShape: Sendable {
    /// A capsule tapering from `ra` at `a` to `rb` at `b`.
    case capsule(SIMD3<Float>, SIMD3<Float>, Float, Float)
    /// An ellipsoid at a centre, its z axis turned to `spin`.
    case ellipsoid(SIMD3<Float>, SIMD3<Float>, simd_quatf)
    /// A box with rounded edges: centre, half size, turn, rounding.
    case box(SIMD3<Float>, SIMD3<Float>, simd_quatf, Float)

    func distance(_ p: SIMD3<Float>) -> Float {
        switch self {
        case let .capsule(a, b, ra, rb):
            let pa = p - a, ba = b - a
            let h = min(1, max(0, simd_dot(pa, ba) / simd_dot(ba, ba)))
            return simd_length(pa - ba * h) - (ra + (rb - ra) * h)
        case let .ellipsoid(c, r, spin):
            let q = spin.inverse.act(p - c)
            let k0 = simd_length(q / r), k1 = simd_length(q / (r * r))
            return k1 > 0 ? k0 * (k0 - 1) / k1 : -r.min()
        case let .box(c, half, spin, round):
            let q = simd_abs(spin.inverse.act(p - c)) - (half - round)
            return simd_length(simd_max(q, .zero)) + min(max(q.x, max(q.y, q.z)), 0) - round
        }
    }

    /// A sphere holding the shape, for culling.
    var bounds: (centre: SIMD3<Float>, radius: Float) {
        switch self {
        case let .capsule(a, b, ra, rb): ((a + b) / 2, simd_length(b - a) / 2 + max(ra, rb))
        case let .ellipsoid(c, r, _): (c, r.max())
        case let .box(c, half, _, _): (c, simd_length(half))
        }
    }
}

nonisolated struct Sculpt<Cover: Hashable> {
    typealias Shape = SculptShape

    struct Part {
        var shape: Shape
        /// How softly it blends with what's already there, metres.
        var blend: Float = 0.03
        var carve = false
        var cover: (SIMD3<Float>) -> Cover
    }

    var parts: [Part] = []

    mutating func add(_ shape: Shape, blend: Float = 0.03, _ cover: @escaping (SIMD3<Float>) -> Cover) {
        parts.append(Part(shape: shape, blend: blend, cover: cover))
    }

    mutating func add(_ shape: Shape, blend: Float = 0.03, _ cover: Cover) {
        add(shape, blend: blend) { _ in cover }
    }

    mutating func carve(_ shape: Shape, blend: Float = 0.01, _ cover: Cover) {
        parts.append(Part(shape: shape, blend: blend, carve: true) { _ in cover })
    }

    static func smoothMin(_ a: Float, _ b: Float, _ k: Float) -> Float {
        guard k > 0 else { return min(a, b) }
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k * 0.25
    }

    /// The surface inside `lo`…`hi`, meshed at `cell` and split by cover.
    func mesh(min lo: SIMD3<Float>, max hi: SIMD3<Float>, cell: Float) -> [Cover: WorldMesh] {
        let shapes = parts.map(\.shape), blends = parts.map(\.blend), carves = parts.map(\.carve)
        let cull = CullGrid(lo: lo, hi: hi, shapes: shapes, margin: (blends.max() ?? 0) + cell * 3)
        let field: @Sendable (SIMD3<Float>) -> Float = { p in
            var d: Float = 1
            var first = true
            for i in cull.candidates(p) {
                let s = shapes[i].distance(p)
                if carves[i] {
                    d = -Self.smoothMin(-d, s, blends[i])
                } else {
                    d = first ? s : Self.smoothMin(d, s, blends[i])
                    first = false
                }
            }
            return d
        }
        let net = SurfaceNets.mesh(min: lo, max: hi, cell: cell, field: field)
        var out: [Cover: WorldMesh] = [:]
        for t in stride(from: 0, to: net.indices.count, by: 3) {
            let ids = (0..<3).map { Int(net.indices[t + $0]) }
            let centre = (net.positions[ids[0]] + net.positions[ids[1]] + net.positions[ids[2]]) / 3
            let nearest = cull.candidates(centre).min { abs(shapes[$0].distance(centre)) < abs(shapes[$1].distance(centre)) }
            guard let nearest else { continue }
            let cover = parts[nearest].cover(centre)
            var mesh = out[cover] ?? WorldMesh()
            let v = ids.map { mesh.vertex(net.positions[$0], net.normals[$0]) }
            mesh.triangle(v[0], v[1], v[2])
            out[cover] = mesh
        }
        return out
    }
}

/// Which shapes can matter in each coarse cell.
nonisolated struct CullGrid: Sendable {
    let lo: SIMD3<Float>, size: Float, n: SIMD3<Int>
    let lists: [[Int]]

    init(lo: SIMD3<Float>, hi: SIMD3<Float>, shapes: [SculptShape], margin: Float) {
        self.lo = lo
        size = 0.03
        n = simd_max(SIMD3<Int>(((hi - lo) / size).rounded(.up)), SIMD3(1, 1, 1))
        let half = size * 0.87
        var lists = [[Int]](repeating: [], count: n.x * n.y * n.z)
        for (s, shape) in shapes.enumerated() {
            let b = shape.bounds
            for k in 0..<n.z {
                for j in 0..<n.y {
                    for i in 0..<n.x {
                        let centre = lo + (SIMD3(Float(i), Float(j), Float(k)) + 0.5) * size
                        if simd_length(centre - b.centre) < b.radius + half + margin { lists[i + n.x * (j + n.y * k)].append(s) }
                    }
                }
            }
        }
        self.lists = lists
    }

    func candidates(_ p: SIMD3<Float>) -> [Int] {
        let c = simd_clamp(SIMD3<Int>(((p - lo) / size).rounded(.down)), .zero, n &- 1)
        return lists[c.x + n.x * (c.y + n.y * c.z)]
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

    static func mesh(min lo: SIMD3<Float>, max hi: SIMD3<Float>, cell: Float, field: @Sendable (SIMD3<Float>) -> Float) -> Net {
        let n = SIMD3<Int>(((hi - lo) / cell).rounded(.up)) &+ 1
        var grid = Grid(lo: lo, cell: cell, n: n, values: [Float](repeating: 0, count: n.x * n.y * n.z))
        let sampling = grid
        grid.values.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let values = buffer
            DispatchQueue.concurrentPerform(iterations: n.z) { k in
                for j in 0..<n.y {
                    for i in 0..<n.x { values[sampling.index(i, j, k)] = field(sampling.point(i, j, k)) }
                }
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
