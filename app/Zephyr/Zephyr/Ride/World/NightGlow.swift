// Ride/World/NightGlow.swift
// Zephyr
//
// The night glow's cards (Glow.metal) for the nearest tiles: a halo on each lamp globe with its streak on wet ground,
// and a halo in front of each window pane. Each card's corners sit a centimetre round its light, flat, so RealityKit
// keeps its triangles; the shader spreads them.

import simd

nonisolated enum NightGlow {
    static let haloSize: Float = 1.6
    static let streakLength: Float = 7
    /// How far each corner sits from its light, across x and z; Glow.metal takes it back off.
    static let seed: Float = 0.01

    /// The tile's glow cards: lamps from its placements, windows from its glass.
    static func mesh(_ geometry: TileGeometry) -> WorldMesh {
        var mesh = WorldMesh()
        guard geometry.key.level == 0 else { return mesh }
        for instance in geometry.scenery.instances where instance.kind == .lampPost {
            let head = instance.transform * SIMD4(TilePart.lampHead, 1)
            let foot = instance.transform * SIMD4(TilePart.lampHead.x, 0, 0, 1)
            card(&mesh, at: SIMD3(head.x, head.y, head.z), normal: [0, 1, 0], size: haloSize, kind: 0)
            card(&mesh, at: SIMD3(foot.x, foot.y, foot.z), normal: [0, 1, 0], size: streakLength, kind: 2)
        }
        for pane in panes(geometry.scenery.glass) {
            card(&mesh, at: pane.center, normal: pane.normal, size: pane.size, kind: 1)
        }
        return mesh
    }

    private static func card(_ mesh: inout WorldMesh, at p: SIMD3<Float>, normal: SIMD3<Float>, size: Float, kind: Float) {
        let ids = [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { x, y in
            mesh.vertex(p + SIMD3(Float(x), 0, Float(y)) * seed, normal, SIMD2(Float(x) * size, Float(y) + kind * 10))
        }
        mesh.triangle(ids[0], ids[1], ids[2])
        mesh.triangle(ids[0], ids[2], ids[3])
    }

    struct Pane { var center: SIMD3<Float>, normal: SIMD3<Float>, size: Float }
    private struct Face { var area: Float, min: SIMD3<Float>, max: SIMD3<Float>, normal: SIMD3<Float> }

    /// The glass's broad faces, front and back of each pane: a card for each, the one inside the wall hidden by it.
    static func panes(_ glass: WorldMesh) -> [Pane] {
        // Faces are the triangles joined by shared corners.
        var parent = Array(0..<glass.positions.count)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for t in stride(from: 0, to: glass.indices.count, by: 3) {
            let a = root(Int(glass.indices[t]))
            for k in 1..<3 { parent[root(Int(glass.indices[t + k]))] = a }
        }
        var faces: [Int: Face] = [:]
        for t in stride(from: 0, to: glass.indices.count, by: 3) {
            let p = (0..<3).map { glass.positions[Int(glass.indices[t + $0])] }
            let area = simd_length(simd_cross(p[1] - p[0], p[2] - p[0])) / 2
            let key = root(Int(glass.indices[t]))
            var face = faces[key] ?? Face(area: 0, min: p[0], max: p[0], normal: glass.normals[Int(glass.indices[t])])
            face.area += area
            for q in p { face.min = simd_min(face.min, q); face.max = simd_max(face.max, q) }
            faces[key] = face
        }
        return faces.values.filter { $0.area > 0.15 && abs($0.normal.y) < 0.3 }.map { face in
            let extent = face.max - face.min
            let size = max(extent.y, simd_length(SIMD2(extent.x, extent.z))) * 0.75 + 0.35
            return Pane(center: (face.min + face.max) / 2, normal: simd_normalize(face.normal), size: size)
        }
    }
}
