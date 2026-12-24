// Ride/WorldGeometry.swift
// Zephyr
//
// Zephyr Ride's world as plain triangles, built from a route: road, terrain and scenery per 1 km chunk. No art assets;
// everything comes from the route's points and seed, so the same route always looks the same.

import Foundation
import simd
import ZephyrKit

/// What a triangle is painted with; one mesh per surface per chunk.
enum WorldSurface: CaseIterable, Hashable, Sendable {
    case grass, grassDry, road, roadLine, sand, rock, snow, trunk, foliage, conifer, roof, wall, water
}

/// Triangles for one surface: flat-shaded, so every triangle carries its own normal.
struct MeshData: Sendable {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var isEmpty: Bool { positions.isEmpty }

    mutating func triangle(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        var n = simd_cross(b - a, c - a)
        let length = simd_length(n)
        guard length > 1e-6 else { return }
        n /= length
        positions += [a, b, c]
        normals += [n, n, n]
    }

    /// A triangle of a solid shape, wound so it faces away from the shape's centre whatever order it's given in.
    mutating func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, outwardFrom center: SIMD3<Float>) {
        let n = simd_cross(b - a, c - a)
        if simd_dot(n, (a + b + c) / 3 - center) < 0 { triangle(a, c, b) } else { triangle(a, b, c) }
    }

    mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>) {
        triangle(a, b, c)
        triangle(a, c, d)
    }
}

/// A chunk's triangles by surface.
struct ChunkGeometry: Sendable {
    let index: Int
    var meshes: [WorldSurface: MeshData] = [:]

    mutating func add(_ surface: WorldSurface, _ build: (inout MeshData) -> Void) {
        var mesh = meshes[surface] ?? MeshData()
        build(&mesh)
        meshes[surface] = mesh
    }
}

/// Route space to world space: x east, y up, z south; heights relative to the route's lowest point.
struct WorldFrame: Sendable {
    let route: Route
    let baseElevation: Double

    init(route: Route) {
        self.route = route
        baseElevation = route.points.map(\.elevationM).min() ?? 0
    }

    func position(x: Double, y: Double, height: Double) -> SIMD3<Float> {
        SIMD3(Float(x), Float(height - baseElevation), Float(-y))
    }

    /// The road's centre at a distance, interpolated between points.
    func center(at distance: Double) -> SIMD3<Float> {
        let d = route.wrap(distance) / Route.spacing
        let i = Int(d), f = Float(d - Double(i))
        let a = route.points[i % route.points.count], b = route.points[(i + 1) % route.points.count]
        let pa = position(x: a.x, y: a.y, height: a.elevationM), pb = position(x: b.x, y: b.y, height: b.elevationM)
        return pa + (pb - pa) * f
    }

    /// The road's direction of travel, flattened.
    func forward(at distance: Double) -> SIMD3<Float> {
        var v = center(at: distance + 8) - center(at: distance - 8)
        v.y = 0
        let length = simd_length(v)
        return length > 0 ? v / length : SIMD3(1, 0, 0)
    }

    func right(at distance: Double) -> SIMD3<Float> {
        let f = forward(at: distance)
        return SIMD3(-f.z, 0, f.x)
    }
}

enum WorldGeometry {
    static let pointsPerChunk = 100
    static let roadHalfWidth: Float = 3.5
    /// Lateral samples of the terrain either side of the road, metres from its centre.
    static let lateral: [Float] = [-320, -160, -70, -24, -8, -4.5, -3.5, 3.5, 4.5, 8, 24, 70, 160, 320]

    static func chunkCount(_ route: Route) -> Int { (route.points.count + pointsPerChunk - 1) / pointsPerChunk }

    /// The ground's height beside the road: a shoulder, then hills that grow with the style, or, on the coast, a drop
    /// to the sea on the left.
    static func groundHeight(frame: WorldFrame, index: Int, lateral l: Float, waterLevel: Float) -> Float {
        let road = frame.position(x: 0, y: 0, height: frame.route.points[index % frame.route.points.count].elevationM).y
        let away = max(0, abs(l) - 6)
        if away == 0 { return road - (abs(l) > roadHalfWidth ? 0.15 : 0) }
        let along = Double(index) * Route.spacing
        let n = Float(noise(along / 60, Double(l) / 60, seed: frame.route.seed))
        let broad = Float(noise(along / 400, Double(l) / 400, seed: frame.route.seed &+ 1))
        switch frame.route.style {
        case .flats:
            return road + n * 0.6 * min(1, away / 20)
        case .coast:
            if l < 0 { return max(waterLevel - 6, road - away * 0.45 + n * 2) }
            return road + (n * 5 + broad * 12 + away * 0.08) * min(1, away / 30)
        case .hills:
            return road + (n * 8 + broad * 40 + away * 0.12 * (broad > 0 ? 1 : -0.5)) * min(1, away / 30)
        case .alpine:
            let side: Float = l > 0 ? 1 : -0.6
            return road + (n * 14 + broad * 60 + away * 0.55 * side) * min(1, away / 25)
        }
    }

    static func waterLevel(frame: WorldFrame) -> Float {
        frame.route.style == .coast ? -4 : -1000
    }

    static func chunk(_ index: Int, frame: WorldFrame) -> ChunkGeometry {
        var chunk = ChunkGeometry(index: index)
        let route = frame.route
        let first = index * pointsPerChunk
        let last = min(route.points.count, first + pointsPerChunk)
        let water = waterLevel(frame: frame)
        var rng = SeededRandom(seed: route.seed &* 1_000_003 &+ UInt64(index))

        for i in first..<last {
            let d0 = Double(i) * Route.spacing, d1 = d0 + Route.spacing
            let c0 = frame.center(at: d0), c1 = frame.center(at: d1)
            let r0 = frame.right(at: d0), r1 = frame.right(at: d1)
            let next = (i + 1) % route.points.count

            // Road, with a dashed centre line and solid edge lines just above it.
            let h = roadHalfWidth
            chunk.add(.road) { $0.quad(c0 - r0 * h, c0 + r0 * h, c1 + r1 * h, c1 - r1 * h) }
            let lift = SIMD3<Float>(0, 0.02, 0)
            chunk.add(.roadLine) { mesh in
                for edge: Float in [-h + 0.3, h - 0.3] {
                    mesh.quad(c0 + r0 * (edge - 0.08) + lift, c0 + r0 * (edge + 0.08) + lift,
                              c1 + r1 * (edge + 0.08) + lift, c1 + r1 * (edge - 0.08) + lift)
                }
                if i % 2 == 0 {
                    mesh.quad(c0 - r0 * 0.07 + lift, c0 + r0 * 0.07 + lift, c1 + r1 * 0.07 + lift, c1 - r1 * 0.07 + lift)
                }
            }

            // Terrain strips either side, painted by height and steepness.
            for (a, b) in zip(lateral, lateral.dropFirst()) where !(a < 0 && b > 0) {
                let p00 = ground(frame, i, a, c0, r0, water), p01 = ground(frame, i, b, c0, r0, water)
                let p10 = ground(frame, next, a, c1, r1, water), p11 = ground(frame, next, b, c1, r1, water)
                let surface = surfaceFor(frame: frame, heights: [p00.y, p01.y, p10.y, p11.y], span: abs(b - a), water: water)
                chunk.add(surface) { $0.quad(p00, p01, p11, p10) }
            }
            if water > -100, i % 4 == 0 {
                // The sea: a band of water out to the horizon on the coast side.
                let near = c0 - r0 * 60, far = c0 - r0 * 2000, near1 = c1 - r1 * 60, far1 = c1 - r1 * 2000
                chunk.add(.water) { mesh in
                    mesh.quad(SIMD3(far.x, water, far.z), SIMD3(near.x, water, near.z),
                              SIMD3(near1.x + (near1.x - near.x) * 3, water, near1.z + (near1.z - near.z) * 3),
                              SIMD3(far1.x + (far1.x - far.x) * 3, water, far1.z + (far1.z - far.z) * 3))
                }
            }
            WorldScenery.place(at: i, frame: frame, center: c0, right: r0, water: water, rng: &rng, into: &chunk)
        }
        return chunk
    }

    // swiftlint:disable:next function_parameter_count
    static func ground(_ frame: WorldFrame, _ index: Int, _ l: Float, _ center: SIMD3<Float>, _ right: SIMD3<Float>,
                       _ water: Float) -> SIMD3<Float> {
        var p = center + right * l
        p.y = groundHeight(frame: frame, index: index, lateral: l, waterLevel: water)
        return p
    }

    static func surfaceFor(frame: WorldFrame, heights: [Float], span: Float, water: Float) -> WorldSurface {
        let low = heights.min() ?? 0, high = heights.max() ?? 0
        let steep = (high - low) / max(span, 1) > 0.7
        switch frame.route.style {
        case .alpine:
            if high > 650 { return .snow }
            return steep || high > 450 ? .rock : .grass
        case .coast:
            if low < water + 2 { return .sand }
            return steep ? .rock : .grassDry
        case .hills: return steep ? .rock : .grass
        case .flats: return .grass
        }
    }

    /// Smooth value noise in -1...1 on a unit grid, the same for a seed on every run.
    static func noise(_ x: Double, _ y: Double, seed: UInt64) -> Double {
        func hash(_ i: Int, _ j: Int) -> Double {
            var h = UInt64(bitPattern: Int64(i)) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(bitPattern: Int64(j)) &* 0xC2B2_AE3D_27D4_EB4F ^ seed
            h = (h ^ (h >> 31)) &* 0xBF58_476D_1CE4_E5B9
            return Double(h >> 11) / Double(1 << 53) * 2 - 1
        }
        let xi = Int(floor(x)), yi = Int(floor(y))
        let fx = x - floor(x), fy = y - floor(y)
        let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        let top = hash(xi, yi) + (hash(xi + 1, yi) - hash(xi, yi)) * sx
        let bottom = hash(xi, yi + 1) + (hash(xi + 1, yi + 1) - hash(xi, yi + 1)) * sx
        return top + (bottom - top) * sy
    }
}
