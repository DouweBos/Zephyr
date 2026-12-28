// Ride/World/WorldMesh.swift
// Zephyr
//
// Indexed, smooth-shaded triangles with a UV each, and the shapes the world is modelled from: lofted tubes,
// ellipsoids, tori and blades. Built off the main thread; turned into a RealityKit mesh on it.

import Foundation
import RealityKit
import simd

nonisolated struct WorldMesh: Sendable {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []

    var isEmpty: Bool { indices.isEmpty }
    var triangleCount: Int { indices.count / 3 }

    @discardableResult
    mutating func vertex(_ position: SIMD3<Float>, _ normal: SIMD3<Float>, _ uv: SIMD2<Float> = .zero) -> UInt32 {
        positions.append(position)
        normals.append(normal)
        uvs.append(uv)
        return UInt32(positions.count - 1)
    }

    mutating func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) { indices += [a, b, c] }

    /// Another mesh moved into place: rotated, scaled and offset.
    mutating func append(_ other: WorldMesh, transform: simd_float4x4 = matrix_identity_float4x4,
                         uv: ((SIMD2<Float>) -> SIMD2<Float>)? = nil) {
        let base = UInt32(positions.count)
        let normalMatrix = simd_float3x3(SIMD3(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
                                         SIMD3(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
                                         SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z))
            .inverse.transpose
        for i in other.positions.indices {
            let p = transform * SIMD4(other.positions[i], 1)
            positions.append(SIMD3(p.x, p.y, p.z))
            normals.append(simd_normalize(normalMatrix * other.normals[i]))
            uvs.append(uv?(other.uvs[i]) ?? other.uvs[i])
        }
        indices += other.indices.map { $0 + base }
    }

    /// Normals averaged from the faces around each vertex, for shapes built from positions alone.
    mutating func recomputeNormals() {
        var sums = [SIMD3<Float>](repeating: .zero, count: positions.count)
        for t in stride(from: 0, to: indices.count, by: 3) {
            let a = Int(indices[t]), b = Int(indices[t + 1]), c = Int(indices[t + 2])
            let n = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            sums[a] += n
            sums[b] += n
            sums[c] += n
        }
        normals = sums.map { simd_length($0) > 1e-9 ? simd_normalize($0) : SIMD3(0, 1, 0) }
    }

    @MainActor
    func resource(named name: String) -> MeshResource? {
        guard !isEmpty else { return nil }
        return try? MeshResource.generate(from: [descriptor(named: name)])
    }

    /// Built off the main actor, so streaming tiles in doesn't hold up a frame.
    func makeResource(named name: String) async -> MeshResource? {
        guard !isEmpty else { return nil }
        return try? await MeshResource(from: [descriptor(named: name)])
    }

    func descriptor(named name: String, material: UInt32 = 0) -> MeshDescriptor {
        var descriptor = MeshDescriptor(name: name)
        descriptor.materials = .allFaces(material)
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)
        return descriptor
    }
}

// MARK: - Shapes

nonisolated extension WorldMesh {
    /// A smooth tube through `path`, an ellipse of `radii` (side, up) at each point, closed at both ends.
    static func loft(_ path: [SIMD3<Float>], radii: [SIMD2<Float>], sides: Int = 12, up: SIMD3<Float> = [0, 1, 0],
                     uv: SIMD2<Float> = .zero) -> WorldMesh {
        var mesh = WorldMesh()
        guard path.count > 1 else { return mesh }
        var rings: [[UInt32]] = []
        for i in path.indices {
            let forward = simd_normalize(path[min(path.count - 1, i + 1)] - path[max(0, i - 1)])
            var side = simd_cross(forward, up)
            if simd_length(side) < 1e-4 { side = simd_cross(forward, [1, 0, 0]) }
            side = simd_normalize(side)
            let top = simd_cross(side, forward)
            rings.append((0..<sides).map { s in
                let a = Float(s) / Float(sides) * 2 * .pi
                let offset = side * cos(a) * radii[i].x + top * sin(a) * radii[i].y
                let normal = simd_normalize(side * cos(a) / max(radii[i].x, 1e-4) + top * sin(a) / max(radii[i].y, 1e-4))
                return mesh.vertex(path[i] + offset, normal, uv)
            })
        }
        for i in 0..<(rings.count - 1) {
            for s in 0..<sides {
                let a = rings[i][s], b = rings[i][(s + 1) % sides], c = rings[i + 1][(s + 1) % sides], d = rings[i + 1][s]
                mesh.triangle(a, d, c)
                mesh.triangle(a, c, b)
            }
        }
        // End caps: fans to a centre point, wound to face out along the tube.
        let start = mesh.vertex(path[0], simd_normalize(path[0] - path[1]), uv)
        let end = mesh.vertex(path[path.count - 1], simd_normalize(path[path.count - 1] - path[path.count - 2]), uv)
        for s in 0..<sides {
            mesh.triangle(start, rings[0][s], rings[0][(s + 1) % sides])
            mesh.triangle(end, rings[rings.count - 1][(s + 1) % sides], rings[rings.count - 1][s])
        }
        return mesh
    }

    /// A straight round tube from `a` to `b`.
    static func tube(_ a: SIMD3<Float>, _ b: SIMD3<Float>, radius: Float, sides: Int = 8) -> WorldMesh {
        loft([a, b], radii: [SIMD2(repeating: radius), SIMD2(repeating: radius)], sides: sides,
             up: abs(simd_normalize(b - a).y) > 0.9 ? [0, 0, 1] : [0, 1, 0])
    }

    /// An ellipsoid of `radii` round `center`; `displace` roughens its surface along the normal.
    static func ellipsoid(_ center: SIMD3<Float>, radii: SIMD3<Float>, rings: Int = 10, segments: Int = 14,
                          uv: SIMD2<Float> = .zero, displace: ((SIMD3<Float>) -> Float)? = nil) -> WorldMesh {
        var mesh = WorldMesh()
        for r in 0...rings {
            let v = Float(r) / Float(rings), phi = v * .pi
            for s in 0...segments {
                let theta = Float(s) / Float(segments) * 2 * .pi
                let unit = SIMD3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
                let push = 1 + (displace?(unit) ?? 0)
                mesh.vertex(center + unit * radii * push, simd_normalize(unit / radii), SIMD2(uv.x, max(uv.y, 1 - v)))
            }
        }
        let row = UInt32(segments + 1)
        for r in 0..<UInt32(rings) {
            for s in 0..<UInt32(segments) {
                let a = r * row + s, b = a + 1, c = a + row + 1, d = a + row
                mesh.triangle(a, b, c)
                mesh.triangle(a, c, d)
            }
        }
        if displace != nil { mesh.recomputeNormals() }
        return mesh
    }

    /// A ring round the z axis (a tyre on its side), `major` to the tube's centre, `minor` its thickness.
    static func torus(major: Float, minor: Float, segments: Int = 36, sides: Int = 8) -> WorldMesh {
        var mesh = WorldMesh()
        for s in 0...segments {
            let a = Float(s) / Float(segments) * 2 * .pi
            let center = SIMD3(cos(a) * major, sin(a) * major, 0)
            let out = SIMD3(cos(a), sin(a), 0)
            for t in 0...sides {
                let b = Float(t) / Float(sides) * 2 * .pi
                let normal = out * cos(b) + SIMD3(0, 0, 1) * sin(b)
                mesh.vertex(center + normal * minor, normal)
            }
        }
        let row = UInt32(sides + 1)
        for s in 0..<UInt32(segments) {
            for t in 0..<UInt32(sides) {
                let a = s * row + t, b = a + 1, c = a + row + 1, d = a + row
                mesh.triangle(a, c, b)
                mesh.triangle(a, d, c)
            }
        }
        return mesh
    }

    /// A box with its normals out of each face.
    static func box(_ center: SIMD3<Float>, size: SIMD3<Float>, uv: SIMD2<Float> = .zero) -> WorldMesh {
        var mesh = WorldMesh()
        let h = size / 2
        // Each face as its normal and two edge directions.
        let faces: [simd_float3x3] = [
            .init([1, 0, 0], [0, 1, 0], [0, 0, 1]), .init([-1, 0, 0], [0, 1, 0], [0, 0, -1]),
            .init([0, 1, 0], [0, 0, 1], [1, 0, 0]), .init([0, -1, 0], [0, 0, -1], [1, 0, 0]),
            .init([0, 0, 1], [0, 1, 0], [-1, 0, 0]), .init([0, 0, -1], [0, 1, 0], [1, 0, 0])
        ]
        for face in faces {
            let n = face.columns.0, u = face.columns.1, v = face.columns.2
            let c = center + n * h
            let corners = [c - u * h - v * h, c + u * h - v * h, c + u * h + v * h, c - u * h + v * h]
            let ids = corners.map { mesh.vertex($0, n, uv) }
            mesh.triangle(ids[0], ids[1], ids[2])
            mesh.triangle(ids[0], ids[2], ids[3])
        }
        return mesh
    }

    /// Two faces leaning together along x at `z`: a row of hedge or vines from afar in four triangles.
    static func ridge(z: Float, length: Float, width: Float, height: Float) -> WorldMesh {
        var mesh = WorldMesh()
        let l = length / 2, w = width / 2
        for side: Float in [1, -1] {
            let normal = simd_normalize(SIMD3<Float>(0, w, side * height))
            let corners: [SIMD3<Float>] = [[-l, 0, z + side * w], [l, 0, z + side * w], [l, height, z], [-l, height, z]]
            let ids = corners.map { mesh.vertex($0, normal, [0.6, 0.8]) }
            let facing = simd_dot(simd_cross(corners[1] - corners[0], corners[2] - corners[0]), normal) > 0
            mesh.triangle(ids[0], facing ? ids[1] : ids[2], facing ? ids[2] : ids[1])
            mesh.triangle(ids[0], facing ? ids[2] : ids[3], facing ? ids[3] : ids[2])
        }
        return mesh
    }

    /// A pitched roof over a `width` by `length` footprint, ridge along z, eaves overhanging.
    static func roof(_ center: SIMD3<Float>, width: Float, length: Float, rise: Float) -> WorldMesh {
        var mesh = WorldMesh()
        let w = width / 2 + 0.35, l = length / 2 + 0.35
        let ridgeA = center + SIMD3(0, rise, -l), ridgeB = center + SIMD3(0, rise, l)
        for side: Float in [-1, 1] {
            let eaveA = center + SIMD3(side * w, -0.15, -l), eaveB = center + SIMD3(side * w, -0.15, l)
            let n = simd_normalize(SIMD3(side * rise, w, 0))
            let ids = [eaveA, eaveB, ridgeB, ridgeA].map { mesh.vertex($0, n) }
            if side > 0 {
                mesh.triangle(ids[0], ids[2], ids[1])
                mesh.triangle(ids[0], ids[3], ids[2])
            } else {
                mesh.triangle(ids[0], ids[1], ids[2])
                mesh.triangle(ids[0], ids[2], ids[3])
            }
        }
        return mesh
    }

    /// A tapered grass blade from `root`, leaning along `lean`, double-sided through the material.
    mutating func blade(root: SIMD3<Float>, lean: SIMD3<Float>, height: Float, width: Float, tint: Float) {
        let side = simd_normalize(SIMD3(-lean.z, 0, lean.x) + SIMD3(0.0001, 0, 0)) * width / 2
        let tip = root + SIMD3(0, height, 0) + lean * height * 0.4
        // Lit like the ground it grows from, so a lawn reads as one surface rather than a thousand flickering cards.
        let normal = simd_normalize(SIMD3(0, 1, 0) + simd_normalize(simd_cross(side, tip - root)) * 0.25)
        let a = vertex(root - side, normal, SIMD2(tint, 0))
        let b = vertex(root + side, normal, SIMD2(tint, 0))
        let c = vertex(tip, normal, SIMD2(tint, 1))
        triangle(a, b, c)
    }
}
