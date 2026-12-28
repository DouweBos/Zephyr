// Ride/World/ClimbArchModel.swift
// Zephyr
//
// A climb's arch, as a summit finish is dressed: lattice towers wrapped in polka-dot banners either side, a deep
// gantry across with the climber's banner, white with red dots and a red roundel each face. Along x (the way it's
// ridden), +z to the rider's right.

import simd

nonisolated extension Scenery {
    /// Over a road of `span` half-width.
    static func summitArch(span: Float) -> SceneryMeshes {
        var out = SceneryMeshes()
        // Towers clear of the flags beside the arch (WorldLife.archFlags, from 2.2 m past the road).
        let post = span + 1.2, height: Float = 8.0, leg: Float = 0.9
        for side: Float in [-1, 1] {
            let z = side * post
            out.rock.append(.box([0, -0.1, z], size: [1.2, 0.5, 1.2]))
            lattice(&out, from: [0, 0, z], to: [0, height, z], width: leg)
            // A wrap round the tower's front and back, polka-dotted, its foot clear of the road's spray.
            for face: Float in [-1, 1] {
                let x = face * (leg / 2 + 0.04)
                out.paint.append(.box([x, 3.6, z], size: [0.04, 4.8, leg + 0.1]))
                polkaDots(&out.climbPaint, centre: [x + face * 0.02, 3.6, z], size: [4.8, leg + 0.1], pitch: 0.42, radius: 0.12)
            }
        }
        // The gantry: a lattice beam across the towers' tops.
        lattice(&out, from: [0, height - 0.5, -post], to: [0, height - 0.5, post], width: 1.0)
        let board = SIMD2<Float>(2.3, post * 2 - leg - 0.2), at = SIMD3<Float>(0, height - 2.25, 0)
        out.paint.append(.box(at, size: [0.08, board.x, board.y]))
        for dy in [-board.x / 2, board.x / 2] { out.climbPaint.append(.box(at + [0, dy, 0], size: [0.1, 0.16, board.y])) }
        for face: Float in [-1, 1] {
            let x = face * 0.05
            polkaDots(&out.climbPaint, centre: at + [x, 0, 0], size: [board.x - 0.4, board.y], pitch: 0.6, radius: 0.15,
                      keepClear: 1.25)
            // The roundel: a red disc, a white peak on it.
            out.climbPaint.append(.loft([at + [x, 0, 0], at + [x * 1.3, 0, 0]], radii: [[0.95, 0.95], [0.95, 0.95]], sides: 24))
            out.paint.append(peak(at + [x * 1.5, -0.1, 0], width: 1.1, height: 0.8))
        }
        return out
    }

    /// A square lattice mast from `a` to `b`: four chords and a rung each metre.
    private static func lattice(_ out: inout SceneryMeshes, from a: SIMD3<Float>, to b: SIMD3<Float>, width: Float) {
        let along = simd_normalize(b - a), length = simd_length(b - a)
        let side = abs(along.y) > 0.9 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0)
        let other = simd_cross(along, side), h = width / 2
        let corners = [side * h + other * h, side * h - other * h, -side * h - other * h, -side * h + other * h]
        for c in corners { out.iron.append(.tube(a + c, b + c, radius: 0.05, sides: 6)) }
        for k in 0...Int(length) {
            let p = a + along * Float(k)
            for i in 0..<4 { out.iron.append(.tube(p + corners[i], p + corners[(i + 1) % 4], radius: 0.03, sides: 4)) }
        }
    }

    /// Red dots in staggered rows over a face `size` (height, width) wide, facing ±x as `centre.x` lies: flat hexagons, so
    /// a summit's arches stay cheap.
    private static func polkaDots(_ mesh: inout WorldMesh, centre: SIMD3<Float>, size: SIMD2<Float>, pitch: Float, radius: Float,
                                  keepClear: Float = 0) {
        let rows = Int(size.x / pitch), columns = Int(size.y / pitch)
        for r in 0..<rows {
            for c in 0..<columns {
                let y = (Float(r) + 0.5) * pitch - Float(rows) * pitch / 2
                let z = (Float(c) + (r % 2 == 0 ? 0.5 : 1)) * pitch - Float(columns) * pitch / 2
                guard abs(z) < size.y / 2 - radius, keepClear == 0 || hypot(y, z) > keepClear else { continue }
                disc(&mesh, centre + [0, y, z], radius: radius, facing: centre.x < 0 ? -1 : 1)
            }
        }
    }

    private static func disc(_ mesh: inout WorldMesh, _ c: SIMD3<Float>, radius: Float, facing: Float) {
        let n = SIMD3<Float>(facing, 0, 0), hub = mesh.vertex(c, n)
        let rim = (0..<6).map { k in
            let a = Float(k) * .pi / 3
            return mesh.vertex(c + [0, cos(a) * radius, sin(a) * radius], n)
        }
        for k in 0..<6 {
            let i = rim[k], j = rim[(k + 1) % 6]
            if facing < 0 { mesh.triangle(hub, j, i) } else { mesh.triangle(hub, i, j) }
        }
    }

    /// A flat white mountain on the roundel, standing off it toward ±x.
    private static func peak(_ base: SIMD3<Float>, width: Float, height: Float) -> WorldMesh {
        var mesh = WorldMesh()
        let n = SIMD3<Float>(base.x > 0 ? 1 : -1, 0, 0)
        let a = mesh.vertex(base + [0, -height / 2, -width / 2], n), b = mesh.vertex(base + [0, -height / 2, width / 2], n)
        let c = mesh.vertex(base + [0, height / 2, width * 0.08], n)
        let d = mesh.vertex(base + [0, height * 0.05, -width * 0.28], n)
        let e = mesh.vertex(base + [0, height * 0.12, width * 0.42], n)
        for (i, j, k) in [(a, b, c), (a, c, d), (b, e, c)] {
            if n.x < 0 { mesh.triangle(i, j, k) } else { mesh.triangle(i, k, j) }
        }
        return mesh
    }
}
