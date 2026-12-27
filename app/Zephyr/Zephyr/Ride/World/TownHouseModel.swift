// Ride/World/TownHouseModel.swift
// Zephyr
//
// Narrow Dutch town houses for the terraces: two or three storeys on fronts of 5–7 m, gable-fronted (stepped, neck or
// plain) or corniced, in plaster, brick or stone, some over a shop with an awning and café tables, some with a balcony.
// Built with the front facing +x (the street), the frontage along z, ground at y = 0.

import simd

nonisolated extension Scenery {
    struct TownHouseStyle: Sendable {
        enum Gable: Sendable { case stepped, neck, pitched, cornice }
        enum Front: Sendable { case plaster, brick, stone }
        var frontage: Float, depth: Float = 10, storeys: Int
        var gable: Gable
        var front: Front
        var shop = false
        /// 0 none, 1 red and white, 2 green and white.
        var awning = 0
        var balcony = false
        var cafe = false
    }

    static let townHouseStyles: [TownHouseStyle] = [
        .init(frontage: 5.2, storeys: 3, gable: .stepped, front: .brick),
        .init(frontage: 6.0, storeys: 2, gable: .neck, front: .plaster, shop: true, awning: 1, cafe: true),
        .init(frontage: 4.8, storeys: 3, gable: .neck, front: .brick, balcony: true),
        .init(frontage: 6.6, storeys: 2, gable: .cornice, front: .plaster, shop: true, awning: 2),
        .init(frontage: 5.6, storeys: 2, gable: .pitched, front: .brick),
        .init(frontage: 7.0, storeys: 3, gable: .cornice, front: .stone, shop: true, balcony: true),
        .init(frontage: 5.0, storeys: 2, gable: .stepped, front: .plaster, shop: true, awning: 2, cafe: true),
        .init(frontage: 6.2, storeys: 3, gable: .pitched, front: .plaster, balcony: true),
        .init(frontage: 5.4, storeys: 2, gable: .neck, front: .stone),
        .init(frontage: 6.4, storeys: 3, gable: .stepped, front: .brick, shop: true, awning: 1)
    ]
    static let townHouseModels: [SceneryMeshes] = townHouseStyles.map(townHouse)

    static func townHouse(_ style: TownHouseStyle) -> SceneryMeshes {
        var out = SceneryMeshes()
        let f = style.frontage, d = style.depth, storey: Float = 2.9, plinth: Float = 0.5
        let h = plinth + Float(style.storeys) * storey, x = d / 2
        out.front(.box([0, h / 2 - 0.5, 0], size: [d, h + 1, f]), style.front)
        out.rock.append(.box([x - 0.2, plinth / 2 - 0.4, 0], size: [0.5, plinth + 0.8, f + 0.02]))
        roofAndGable(style, h: h, into: &out)

        let face = Facade(origin: [x, 0, 0], normal: [1, 0, 0], right: [0, 0, -1])
        let bays = f > 5.8 ? 3 : 2
        let along = (0..<bays).map { (Float($0) + 0.5) / Float(bays) * f - f / 2 }
        for row in 1..<style.storeys {
            let y = plinth + Float(row) * storey + 1.35
            for a in along { window(&out, face, along: a, y: y, size: [0.95, 1.55], shutters: false) }
        }
        if style.balcony { balcony(&out, face, y: plinth + storey, width: f - 0.8) }
        if style.shop {
            shopfront(&out, face, style: style, plinth: plinth)
        } else {
            door(&out, face, along: along[0])
            for a in along.dropFirst() { window(&out, face, along: a, y: plinth + 1.3, size: [0.95, 1.45], shutters: false) }
        }
        if style.cafe { cafeTables(&out, at: x + 1.4, frontage: f) }
        return out
    }

    /// The roof over the house and the front wall above the eaves that gives the street its skyline.
    private static func roofAndGable(_ style: TownHouseStyle, h: Float, into out: inout SceneryMeshes) {
        let f = style.frontage, d = style.depth, x = d / 2
        guard style.gable != .cornice else {
            // A flat front with a cornice, the roof behind it running along the street.
            out.roof.append(.tiledRoof([-0.6, h, 0], width: d - 1.4, length: f - 0.2, rise: 1.6))
            out.front(.box([x - 0.15, h + 0.45, 0], size: [0.3, 0.9, f]), style.front)
            out.wall.append(.box([x + 0.05, h + 0.95, 0], size: [0.5, 0.18, f + 0.2]))
            return
        }
        let rise = f * (style.gable == .pitched ? 0.55 : 0.95)
        out.roof.append(roofAlongX([-0.25, h, 0], width: f - 0.3, length: d - 0.4, rise: rise))
        switch style.gable {
        case .stepped:
            // Steps up each side to a chimney-like top.
            let steps = 4
            for k in 0..<steps {
                let t = Float(k) / Float(steps), width = f * (1 - t * 0.85), tall = rise / Float(steps)
                out.front(.box([x - 0.2, h + tall * (Float(k) + 0.5), 0], size: [0.4, tall, width]), style.front)
                out.rock.append(.box([x - 0.15, h + tall * Float(k + 1) + 0.06, 0], size: [0.55, 0.12, width + 0.1]))
            }
        case .neck:
            // Shoulders, then a tall neck crowned with a little pediment.
            out.front(.box([x - 0.2, h + rise * 0.18, 0], size: [0.4, rise * 0.36, f]), style.front)
            out.front(.box([x - 0.2, h + rise * 0.62, 0], size: [0.4, rise * 0.56, f * 0.46]), style.front)
            out.wall.append(.box([x - 0.12, h + rise * 0.36 + 0.06, 0], size: [0.5, 0.12, f + 0.1]))
            out.wall.append(.box([x - 0.12, h + rise * 0.9 + 0.08, 0], size: [0.55, 0.16, f * 0.52]))
            for s: Float in [-1, 1] {
                out.wall.append(.box([x - 0.12, h + rise * 0.47, s * f * 0.31], size: [0.45, rise * 0.2, f * 0.16]))
            }
        case .pitched, .cornice:
            out.front(gableTriangle(x: x, width: f, base: h, rise: rise - 0.1), style.front)
        }
        // A hoist beam and a small attic window, as on the old merchants' houses.
        let attic = Facade(origin: [x, 0, 0], normal: [1, 0, 0], right: [0, 0, -1])
        window(&out, attic, along: 0, y: h + rise * 0.34, size: [0.7, 0.9], shutters: false)
        if style.gable != .pitched { out.trunk.append(.box([x + 0.5, h + rise * 0.78, 0], size: [1.1, 0.16, 0.16])) }
    }

    private static func gableTriangle(x: Float, width: Float, base: Float, rise: Float) -> WorldMesh {
        var mesh = WorldMesh()
        let n = SIMD3<Float>(1, 0, 0)
        let ids = [SIMD3(x, base, width / 2), SIMD3(x, base, -width / 2), SIMD3(x, base + rise, 0)].map { mesh.vertex($0, n) }
        mesh.triangle(ids[0], ids[1], ids[2])
        return mesh
    }

    /// A shop's ground floor: a wide window in a dark frame, a door, a fascia and maybe a striped awning.
    private static func shopfront(_ out: inout SceneryMeshes, _ face: Facade, style: TownHouseStyle, plinth: Float) {
        let f = style.frontage, glass = f - 2.0
        out.glass.append(face.box(-0.6, 1.55, wide: glass, tall: 2.3, deep: 0.06, out: 0.02))
        out.iron.append(face.box(-0.6, 1.55, wide: glass + 0.24, tall: 2.5, deep: 0.1, out: 0))
        out.roof.append(face.box(f / 2 - 0.85, 1.15, wide: 0.95, tall: 2.2, deep: 0.08, out: 0.03))
        out.iron.append(face.box(0, 3.05, wide: f - 0.2, tall: 0.5, deep: 0.14, out: 0.04))
        guard style.awning > 0 else { return }
        // Stripes down a canvas sloping out over the pavement.
        let stripes = Int(f / 0.5), slope: Float = 0.42, reach: Float = 1.7
        let tilt = simd_float4x4(simd_quatf(angle: -slope, axis: [0, 0, 1]))
        for k in 0..<stripes {
            let z = (Float(k) + 0.5) / Float(stripes) * (f - 0.3) - (f - 0.3) / 2
            let piece = WorldMesh.box(.zero, size: [reach, 0.04, (f - 0.3) / Float(stripes)])
                .transformed(tilt, offset: face.origin + [reach / 2 * cos(slope), 2.95 - reach / 2 * sin(slope), z])
            if k % 2 == 0 {
                out.paint.append(piece)
            } else if style.awning == 1 {
                out.climbPaint.append(piece)
            } else {
                out.sprintPaint.append(piece)
            }
        }
    }

    private static func balcony(_ out: inout SceneryMeshes, _ face: Facade, y: Float, width: Float) {
        out.rock.append(face.box(0, y + 0.05, wide: width, tall: 0.16, deep: 0.9, out: 0.45))
        out.iron.append(face.box(0, y + 1.05, wide: width, tall: 0.06, deep: 0.06, out: 0.88))
        for k in 0...Int(width / 0.25) {
            let a = Float(k) * 0.25 - width / 2
            out.iron.append(face.box(a, y + 0.6, wide: 0.03, tall: 0.9, deep: 0.03, out: 0.88))
        }
        for s: Float in [-1, 1] {
            out.iron.append(face.box(s * width / 2, y + 0.6, wide: 0.05, tall: 0.9, deep: 0.85, out: 0.45))
        }
    }

    /// Two tables with chairs under a parasol on the pavement in front.
    private static func cafeTables(_ out: inout SceneryMeshes, at x: Float, frontage: Float) {
        for z in [-frontage * 0.22, frontage * 0.24] {
            let base = SIMD3<Float>(x, 0, z)
            out.iron.append(.tube(base, base + [0, 0.72, 0], radius: 0.04, sides: 6))
            out.paint.append(.loft([base + [0, 0.72, 0], base + [0, 0.76, 0]], radii: [[0.36, 0.36], [0.36, 0.36]], sides: 10))
            for s: Float in [-1, 1] {
                let seat = base + [0, 0, s * 0.62]
                out.iron.append(.box(seat + [0, 0.45, 0], size: [0.42, 0.05, 0.42]))
                out.iron.append(.box(seat + [0, 0.22, 0], size: [0.05, 0.45, 0.05]))
                out.iron.append(.box(seat + [0, 0.7, s * 0.2], size: [0.42, 0.5, 0.04]))
            }
            out.iron.append(.tube(base + [0, 0.76, 0], base + [0, 2.3, 0], radius: 0.025, sides: 5))
            out.climbPaint.append(.loft([base + [0, 2.05, 0], base + [0, 2.3, 0], base + [0, 2.45, 0]],
                                        radii: [[1.2, 1.2], [0.7, 0.7], [0.05, 0.05]], sides: 8))
        }
    }

    /// The town houses as plain blocks under their roofs, for towns seen from afar.
    static let farTownHouses: [SceneryMeshes] = townHouseStyles.map { style in
        var out = SceneryMeshes()
        let h = 0.5 + Float(style.storeys) * 2.9
        out.wall.append(.box([0, h / 2 - 0.5, 0], size: [style.depth, h + 1, style.frontage]))
        out.roof.append(roofAlongX([0, h, 0], width: style.frontage, length: style.depth, rise: style.frontage * 0.6))
        return out
    }
}

nonisolated private extension SceneryMeshes {
    /// The front's material: plaster takes the wall's paint, brick the roof's clay, stone the rock.
    mutating func front(_ mesh: WorldMesh, _ front: Scenery.TownHouseStyle.Front) {
        switch front {
        case .plaster: wall.append(mesh)
        case .brick: roof.append(mesh)
        case .stone: rock.append(mesh)
        }
    }
}
