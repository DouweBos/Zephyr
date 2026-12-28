// Ride/World/LifeScenery.swift
// Zephyr
//
// The island's life as scenery: fans, cows, sheep, sailing boats, flags, bunting and the windmills' sails, where
// ZephyrKit's WorldLife puts them. Here they're cheap, still models in the tile's own materials (the iPhone's 60 fps
// budget); Zephyr World draws its own animated ones in their places.

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    /// People in each of the eight builds Zephyr World has, by the clothes' colours the tile materials carry.
    static let fans: [SceneryMeshes] = (0..<8).map(fan)
    static let cows = [cow(sheep: false), cow(sheep: true)]
    static let sailboat = makeSailboat()
    /// Sprint green, climb red and white, then four in the towns' colours.
    static let flags = (0..<6).map(flag)
    /// A metre-wide string of pennants across the street, stretched to its width when placed.
    static let buntings = (0..<3).map(bunting)
    static let windmillSails = makeWindmillSails()

    /// The mill with its sails at rest on the hub, as one model, for lineups.
    static var windmillWithSails: SceneryMeshes {
        var out = windmill
        var hub = matrix_identity_float4x4
        hub.columns.3 = SIMD4(windmillHub, 1)
        out.append(windmillSails, transform: hub)
        return out
    }

    static let lifeModels: [(SceneryKind, [SceneryMeshes])] = [
        (.fan, fans), (.cow, [cows[0]]), (.sheep, [cows[1]]), (.sailboat, [sailboat]), (.flag, flags), (.bunting, buntings),
        (.sails, [windmillSails])
    ]

    /// The life in a tile: people, flags, bunting and boats out to level 1, animals on the nearest tiles only.
    static func life(_ key: TileKey, map: WorldMap, ground: DrawnGround?, into out: inout SceneryMeshes) {
        guard key.level <= 1 else { return }
        for spot in WorldLife.spots(minX: key.minX, minY: key.minY, size: key.size, map: map, animals: key.level == 0) {
            let h = spot.kind == .sailboat ? IslandTerrain.seaLevel : ground?.sample(spot.x, spot.y).height ?? map.height(x: spot.x, y: spot.y)
            // Models face -z, which `place` turns to a quarter turn left of its angle.
            let facing = Float(spot.heading) - .pi / 2
            switch spot.kind {
            case .fan:
                let variant = spot.variant + 8 * spot.pose.rawValue
                out.place(.fan, variant: variant, fans[spot.variant], transform: place(spot.x, spot.y, h, turn: facing, scale: 1))
            case .cow:
                out.place(.cow, variant: spot.variant, cows[0], transform: place(spot.x, spot.y, h, turn: facing, scale: 1))
            case .sheep:
                out.place(.sheep, variant: spot.variant, cows[1], transform: place(spot.x, spot.y, h, turn: facing, scale: 1))
            case .sailboat:
                out.place(.sailboat, variant: spot.variant, sailboat, transform: place(spot.x, spot.y, h, turn: facing, scale: 1))
            case .flag:
                let variant = min(flags.count - 1, spot.variant)
                out.place(.flag, variant: variant, flags[variant], transform: place(spot.x, spot.y, h, turn: Float(spot.heading), scale: 1))
            case .bunting:
                var m = place(spot.x, spot.y, h, turn: Float(spot.heading), scale: 1)
                m.columns.2 *= Float(spot.spanM)
                out.place(.bunting, variant: spot.variant, buntings[spot.variant], transform: m)
            }
        }
        for mark in Landmark.aeolia where mark.kind == .windmill && mark.x >= key.minX && mark.x < key.minX + key.size
            && mark.y >= key.minY && mark.y < key.minY + key.size {
            // As `landmarks` stands the mill, then up and out to its hub.
            let mill = place(mark.x, mark.y, map.height(x: mark.x, y: mark.y) - 0.3, turn: Float(mark.heading), scale: 1)
            var hub = matrix_identity_float4x4
            hub.columns.3 = SIMD4(windmillHub, 1)
            out.place(.sails, windmillSails, transform: mill * hub)
        }
    }

    /// A standing figure, about 1.7 m: legs, a torso in a shirt colour, arms, head and hair.
    private static func fan(_ build: Int) -> SceneryMeshes {
        var out = SceneryMeshes()
        let height: Float = [1.0, 0.95, 0.97, 1.04, 0.95, 0.78, 0.92, 1.06][build]
        let wide: Float = [1.0, 0.9, 1.15, 0.92, 1.0, 0.8, 0.95, 1.2][build]
        var body = WorldMesh(), skin = WorldMesh(), legs = WorldMesh(), hair = WorldMesh()
        for side: Float in [-1, 1] {
            legs.append(.tube([0.1 * side * wide, 0.02, 0], [0.09 * side * wide, 0.86, 0], radius: 0.075, sides: 5))
            body.append(.tube([0.21 * side * wide, 1.38, 0], [0.25 * side * wide, 0.82, 0.02], radius: 0.05, sides: 5))
        }
        body.append(.loft([[0, 0.84, 0], [0, 1.15, 0], [0, 1.42, 0]], radii: [[0.17 * wide, 0.11], [0.17 * wide, 0.12], [0.2 * wide, 0.11]],
                          sides: 6))
        skin.append(.ellipsoid([0, 1.57, 0], radii: [0.09, 0.115, 0.1], rings: 4, segments: 6))
        hair.append(.ellipsoid([0, 1.63, 0.015], radii: [0.095, 0.07, 0.1], rings: 3, segments: 6))
        let scale = simd_float4x4(diagonal: [1, height, 1, 1])
        let shirts = [\SceneryMeshes.climbPaint, \.paint, \.sprintPaint, \.roof, \.climbPaint, \.sprintPaint, \.paint, \.roof]
        out[keyPath: shirts[build]].append(body, transform: scale)
        out.wall.append(skin, transform: scale)
        out.iron.append(legs, transform: scale)
        out.trunk.append(hair, transform: scale)
        return out
    }

    /// A cow (or, smaller and woollier, a sheep) grazing, facing -z.
    private static func cow(sheep: Bool) -> SceneryMeshes {
        var out = SceneryMeshes()
        let s: Float = sheep ? 0.55 : 1
        var coat = WorldMesh(), dark = WorldMesh()
        coat.append(.ellipsoid([0, 1.2 * s, 0.1 * s], radii: [0.38 * s, 0.42 * s, 1.05 * s] * (sheep ? 1.15 : 1), rings: 5, segments: 8))
        let head = WorldMesh.loft([[0, 1.25 * s, -0.8 * s], [0, 1.0 * s, -1.25 * s], [0, 0.8 * s, -1.5 * s]],
                                  radii: [[0.17 * s, 0.2 * s], [0.13 * s, 0.17 * s], [0.1 * s, 0.11 * s]], sides: 6)
        if sheep { dark.append(head) } else { coat.append(head) }
        for x: Float in [-0.24, 0.24] {
            for z: Float in [-0.62, 0.72] { dark.append(.tube([x * s, 0, z * s], [x * s, 0.95 * s, z * s], radius: 0.07 * s, sides: 5)) }
        }
        if sheep { out.paint.append(coat) } else { out.wall.append(coat) }
        out.iron.append(dark)
        return out
    }

    /// A 9 m yacht under sail: white hull, mast and two sails, bow toward -z.
    private static func makeSailboat() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.paint.append(.loft([[0, 0.3, 4.2], [0, 0.35, 1.5], [0, 0.4, -2.5], [0, 0.6, -4.5]],
                               radii: [[0.9, 0.35], [1.4, 0.45], [1.3, 0.45], [0.1, 0.25]], sides: 8))
        out.iron.append(.tube([0, 0.5, -0.6], [0, 12, -0.6], radius: 0.07, sides: 5))
        out.paint.append(.box([0, 6.6, 1.3], size: [0.03, 9.6, 3.6]).transformed(simd_float4x4(simd_quatf(angle: -0.17, axis: [1, 0, 0])),
                                                                               offset: .zero))
        out.paint.append(.box([0, 5.6, -2.4], size: [0.03, 8.5, 2.6]).transformed(simd_float4x4(simd_quatf(angle: 0.2, axis: [1, 0, 0])),
                                                                                offset: .zero))
        return out
    }

    /// A pole with a flag hanging from its top, flying along +x.
    private static func flag(_ colours: Int) -> SceneryMeshes {
        var out = SceneryMeshes()
        out.iron.append(.tube([0, 0, 0], [0, 4.2, 0], radius: 0.035, sides: 5))
        let cloth = WorldMesh.box([0.6, 3.75, 0], size: [1.2, 0.8, 0.02])
        let parts = [\SceneryMeshes.sprintPaint, \.climbPaint, \.climbPaint, \.roof, \.paint, \.sprintPaint]
        out[keyPath: parts[colours]].append(cloth)
        return out
    }

    /// Pennants on a line across z from -1 to 1 (scaled to the street), sagging to 4.6 m in the middle.
    private static func bunting(_ scheme: Int) -> SceneryMeshes {
        var out = SceneryMeshes()
        let parts = [\SceneryMeshes.climbPaint, \.paint, \.sprintPaint, \.roof]
        let count = 14
        for k in 0..<count {
            let z = (Float(k) + 0.5) / Float(count) * 2 - 1, sag = 5.4 - 0.8 * (1 - z * z)
            var pennant = WorldMesh()
            let a = pennant.vertex([0, sag, z - 0.05], [1, 0, 0]), b = pennant.vertex([0, sag, z + 0.05], [1, 0, 0])
            let c = pennant.vertex([0, sag - 0.32, z], [1, 0, 0])
            pennant.triangle(a, b, c)
            pennant.triangle(a, c, b)
            out[keyPath: parts[(k + scheme) % parts.count]].append(pennant)
        }
        return out
    }
}
