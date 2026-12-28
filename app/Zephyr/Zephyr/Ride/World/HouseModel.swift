// Ride/World/HouseModel.swift
// Zephyr
//
// Village houses: plastered walls on a stone plinth, gables, a tiled roof with depth at its eaves, framed windows with
// sills and shutters, doors and a chimney. Built along x (width) and z (length, the ridge), ground at y = 0.

import simd

nonisolated extension Scenery {
    struct HouseStyle: Sendable {
        var width: Float, length: Float, height: Float
        var pitch: Float = 0.45
        var shutters = false
        /// What the walls are: plaster takes the wall's paint, stone the rock, brick the roof's clay.
        var finish: TownHouseStyle.Front = .plaster
    }

    static func house(_ style: HouseStyle) -> SceneryMeshes {
        var out = SceneryMeshes()
        let w = style.width, l = style.length, h = style.height, rise = w * style.pitch
        var walls = WorldMesh()
        walls.append(.box([0, h / 2 - 0.5, 0], size: [w, h + 1, l]))
        out.rock.append(.box([0, -0.3, 0], size: [w + 0.08, 1.4, l + 0.08]))
        out.roof.append(.tiledRoof([0, h, 0], width: w, length: l, rise: rise))
        for end: Float in [-1, 1] { walls.append(gable(z: end * l / 2, width: w, base: h, rise: rise - 0.14)) }
        // A chimney through the ridge's lee side, capped.
        walls.append(.box([w * 0.2, h + rise * 0.9, l * 0.28], size: [0.75, rise * 1.1, 0.75]))
        switch style.finish {
        case .plaster: out.wall.append(walls)
        case .stone: out.rock.append(walls)
        case .brick: out.roof.append(walls)
        }
        out.iron.append(.box([w * 0.2, h + rise * 1.46, l * 0.28], size: [0.9, 0.08, 0.9]))

        let rows: [Float] = h > 7.2 ? [1.55, 4.15, 6.75] : h > 4.6 ? [1.55, 4.15] : [1.55]
        for side: Float in [-1, 1] {
            // Long sides: windows in bays, a door in the middle bay below.
            let face = Facade(origin: [side * w / 2, 0, 0], normal: [side, 0, 0], right: [0, 0, -side])
            let bays = max(2, Int((l - 1.2) / 2.3))
            for bay in 0..<bays {
                let along = (Float(bay) + 0.5) / Float(bays) * l - l / 2
                for (row, y) in rows.enumerated() {
                    if row == 0, bay == bays / 2 {
                        door(&out, face, along: along)
                    } else {
                        window(&out, face, along: along, y: y, size: [1.05, row == 0 ? 1.35 : 1.15], shutters: style.shutters)
                    }
                }
            }
            // Gable ends: a window each side of the middle below, one small one up in the gable.
            let end = Facade(origin: [0, 0, side * l / 2], normal: [0, 0, side], right: [side, 0, 0])
            for (row, y) in rows.enumerated() {
                for along: Float in [-w * 0.24, w * 0.24] {
                    window(&out, end, along: along, y: y, size: [0.95, row == 0 ? 1.3 : 1.1], shutters: style.shutters)
                }
            }
            window(&out, end, along: 0, y: h + rise * 0.38, size: [0.7, 0.8], shutters: false)
        }
        return out
    }

    /// A wall's outside: where it is, which way it faces and which way is right as you look at it.
    struct Facade {
        let origin: SIMD3<Float>, normal: SIMD3<Float>, right: SIMD3<Float>

        func point(_ along: Float, _ y: Float, _ out: Float) -> SIMD3<Float> { origin + right * along + [0, y, 0] + normal * out }
        /// An axis-aligned box `wide` along the wall, `tall`, standing `deep` off it.
        func box(_ along: Float, _ y: Float, wide: Float, tall: Float, deep: Float, out: Float) -> WorldMesh { // swiftlint:disable:this function_parameter_count line_length
            .box(point(along, y, out), size: abs(right) * wide + [0, tall, 0] + abs(normal) * deep)
        }
    }

    static func window(_ out: inout SceneryMeshes, _ face: Facade, along: Float, y: Float, size: SIMD2<Float>, // swiftlint:disable:this function_parameter_count line_length
                       shutters: Bool) {
        let (wide, tall) = (size.x, size.y), bar: Float = 0.08
        out.glass.append(face.box(along, y, wide: wide, tall: tall, deep: 0.06, out: -0.01))
        // Frame and glazing bars stand proud of the glass.
        for s: Float in [-1, 1] {
            out.wall.append(face.box(along + s * (wide + bar) / 2, y, wide: bar, tall: tall + bar * 2, deep: 0.16, out: 0))
            out.wall.append(face.box(along, y + s * (tall + bar) / 2, wide: wide, tall: bar, deep: 0.16, out: 0))
        }
        out.wall.append(face.box(along, y, wide: 0.045, tall: tall, deep: 0.1, out: 0))
        out.wall.append(face.box(along, y + tall * 0.18, wide: wide, tall: 0.045, deep: 0.1, out: 0))
        out.rock.append(face.box(along, y - tall / 2 - bar - 0.04, wide: wide + 0.34, tall: 0.08, deep: 0.3, out: 0.06))
        if shutters {
            for s: Float in [-1, 1] {
                out.iron.append(face.box(along + s * (wide * 0.75 + bar + 0.04), y, wide: wide / 2, tall: tall + 0.1,
                                         deep: 0.05, out: 0.03))
            }
        }
    }

    static func door(_ out: inout SceneryMeshes, _ face: Facade, along: Float) {
        let wide: Float = 1.0, tall: Float = 2.15
        // Painted the roof's red, as village doors often are.
        out.roof.append(face.box(along, tall / 2 + 0.3, wide: wide, tall: tall, deep: 0.08, out: 0))
        // A fanlight over it, a frame round it and a step up to it.
        out.glass.append(face.box(along, tall + 0.55, wide: wide, tall: 0.4, deep: 0.06, out: -0.01))
        for s: Float in [-1, 1] {
            out.wall.append(face.box(along + s * (wide + 0.1) / 2, tall / 2 + 0.55, wide: 0.1, tall: tall + 0.7, deep: 0.18, out: 0))
        }
        out.wall.append(face.box(along, tall + 0.8, wide: wide + 0.2, tall: 0.1, deep: 0.18, out: 0))
        out.wall.append(face.box(along, tall + 0.3, wide: wide, tall: 0.07, deep: 0.14, out: 0))
        out.rock.append(face.box(along, 0.15, wide: wide + 0.5, tall: 0.3, deep: 0.9, out: 0.3))
    }

    /// The triangle of wall under the roof's end.
    private static func gable(z: Float, width: Float, base: Float, rise: Float) -> WorldMesh {
        var mesh = WorldMesh()
        let n = SIMD3<Float>(0, 0, z > 0 ? 1 : -1)
        let ids = [SIMD3(-width / 2, base, z), SIMD3(width / 2, base, z), SIMD3(0, base + rise, z)].map { mesh.vertex($0, n) }
        if z > 0 { mesh.triangle(ids[0], ids[1], ids[2]) } else { mesh.triangle(ids[0], ids[2], ids[1]) }
        return mesh
    }
}

nonisolated extension WorldMesh {
    /// A pitched roof with thickness: tiled slopes (uv in metres, u along the ridge, v down the slope), an underside and
    /// the board along each edge. Ridge along z, eaves overhanging.
    static func tiledRoof(_ center: SIMD3<Float>, width: Float, length: Float, rise: Float, thickness: Float = 0.16) -> WorldMesh {
        var mesh = WorldMesh()
        let w = width / 2 + 0.4, l = length / 2 + 0.4, slope = simd_length(SIMD2(w, rise + 0.15))
        let ridge = center + SIMD3(0, rise, 0), drop = SIMD3<Float>(0, -thickness, 0)
        func quad(_ p: [SIMD3<Float>], _ n: SIMD3<Float>, _ uv: [SIMD2<Float>] = [.zero, .zero, .zero, .zero]) {
            let ids = (0..<4).map { mesh.vertex(p[$0], n, uv[$0]) }
            // Wind each quad to face its normal.
            if simd_dot(simd_cross(p[1] - p[0], p[2] - p[0]), n) > 0 {
                mesh.triangle(ids[0], ids[1], ids[2])
                mesh.triangle(ids[0], ids[2], ids[3])
            } else {
                mesh.triangle(ids[0], ids[2], ids[1])
                mesh.triangle(ids[0], ids[3], ids[2])
            }
        }
        for side: Float in [-1, 1] {
            let eaveA = center + SIMD3(side * w, -0.15, -l), eaveB = center + SIMD3(side * w, -0.15, l)
            let ridgeA = ridge + SIMD3(0, 0, -l), ridgeB = ridge + SIMD3(0, 0, l)
            let n = simd_normalize(SIMD3(side * (rise + 0.15), w, 0))
            quad([eaveA, eaveB, ridgeB, ridgeA], n, [[-l, slope], [l, slope], [l, 0], [-l, 0]])
            quad([eaveA + drop, eaveB + drop, ridgeB + drop, ridgeA + drop], -n)
            quad([eaveA, eaveB, eaveB + drop, eaveA + drop], [side, 0, 0])
            for end: Float in [-1, 1] {
                let a = end < 0 ? eaveA : eaveB, b = end < 0 ? ridgeA : ridgeB
                quad([a, b, b + drop, a + drop], [0, 0, end])
            }
        }
        // A ridge cap of half-round tiles.
        mesh.append(.loft([ridge + SIMD3(0, 0.02, -l), ridge + SIMD3(0, 0.02, l)], radii: [[0.14, 0.12], [0.14, 0.12]], sides: 6))
        return mesh
    }
}
