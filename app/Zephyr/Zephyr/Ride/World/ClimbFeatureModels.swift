// Ride/World/ClimbFeatureModels.swift
// Zephyr
//
// The climbs' one-offs, Zephyr's own designs: an alpine chapel with a spired bell tower, a café terrace under
// parasols, a pass sign, the Ventoux-style weather station with its red-and-white mast, and banks of snow cut back
// from the road. Fronts face -x (toward riders coming, as `facingRiders` places them) unless noted.

import simd
import ZephyrKit

nonisolated extension Scenery {
    enum ClimbFeature: Int, CaseIterable, Sendable {
        case chapel, terrace, passSign
    }

    static let climbFeatures: [SceneryMeshes] = [alpineChapel(), cafeTerrace(), passSign()]
    /// The Stelvio's ploughed snow wall, one run of it (`snowWall()`).
    static let snowBanks: [SceneryMeshes] = [snowWall()]

    /// A stone nave along x under a clay roof, a square bell tower at its -x end with a slated spire.
    private static func alpineChapel() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.rock.append(.box([1.5, 2.2, 0], size: [12, 5.4, 7]))
        // The terrace it stands on, walled down to the slope below.
        out.rock.append(.box([-0.5, -5.6, 0], size: [17, 11, 10]))
        out.roof.append(roofAlongX([1.5, 4.9, 0], width: 7, length: 12, rise: 3.0))
        for end: Float in [-1, 1] {
            var gable = WorldMesh()
            let x = 1.5 + end * 6, n = SIMD3<Float>(end, 0, 0)
            let ids = [SIMD3<Float>(x, 4.9, -3.5), [x, 4.9, 3.5], [x, 7.8, 0]].map { gable.vertex($0, n) }
            if end > 0 { gable.triangle(ids[0], ids[2], ids[1]) } else { gable.triangle(ids[0], ids[1], ids[2]) }
            out.rock.append(gable)
        }
        for side: Float in [-1, 1] {
            let face = Facade(origin: [1.5, 0, side * 3.5], normal: [0, 0, side], right: [side, 0, 0])
            for along: Float in [-3, 0.5, 4] { out.glass.append(face.box(along, 3.0, wide: 0.7, tall: 2.2, deep: 0.06, out: -0.01)) }
        }
        // The tower: stone shaft, belfry openings, a spire and its cross.
        out.rock.append(.box([-5.8, 6.5, 0], size: [3.4, 14, 3.4]))
        for (n, r) in [(SIMD3<Float>(-1, 0, 0), SIMD3<Float>(0, 0, 1)), ([0, 0, 1], [1, 0, 0]), ([0, 0, -1], [-1, 0, 0])] {
            let face = Facade(origin: [-5.8, 0, 0] + n * 1.7, normal: n, right: r)
            out.iron.append(face.box(0, 11.6, wide: 0.9, tall: 1.6, deep: 0.06, out: 0))
        }
        out.iron.append(pyramid([-5.8, 13.5, 0], base: 3.8, height: 6.5))
        out.iron.append(.tube([-5.8, 19.8, 0], [-5.8, 21.4, 0], radius: 0.06, sides: 6))
        out.iron.append(.box([-5.8, 21.0, 0], size: [0.08, 0.08, 0.8]))
        let door = Facade(origin: [-7.5, 0, 0], normal: [-1, 0, 0], right: [0, 0, 1])
        Scenery.door(&out, door, along: 0)
        return out
    }

    /// Four tables with their chairs under red and white parasols, on a paved deck, along x.
    private static func cafeTerrace() -> SceneryMeshes {
        var out = SceneryMeshes()
        out.rock.append(.box([0, -0.2, 0], size: [12, 0.5, 4.5]))
        for k in 0..<4 {
            let c = SIMD3<Float>(Float(k) * 3 - 4.5, 0, 0)
            out.iron.append(.tube(c, c + [0, 0.74, 0], radius: 0.04, sides: 6))
            out.paint.append(.loft([c + [0, 0.74, 0], c + [0, 0.77, 0]], radii: [[0.4, 0.4], [0.4, 0.4]], sides: 12))
            for a in stride(from: Float(0.4), to: 2 * .pi, by: .pi / 2) {
                let p = c + [cos(a) * 0.75, 0, sin(a) * 0.75]
                out.iron.append(.box(p + [0, 0.23, 0], size: [0.42, 0.46, 0.42]))
                out.iron.append(.box(p + [cos(a) * 0.19, 0.7, sin(a) * 0.19], size: [0.06, 0.5, 0.06] + abs(SIMD3(sin(a), 0, cos(a))) * 0.36))
            }
            out.iron.append(.tube(c + [0, 0.77, 0], c + [0, 2.5, 0], radius: 0.03, sides: 6))
            let shade = WorldMesh.loft([c + [0, 2.1, 0], c + [0, 2.55, 0]], radii: [[1.35, 1.35], [0.05, 0.05]], sides: 8)
            if k % 2 == 0 { out.climbPaint.append(shade) } else { out.paint.append(shade) }
        }
        return out
    }

    /// A white panel on two posts, red-bordered, a white peak on a red disc beside the altitude (placed as glyphs).
    private static func passSign() -> SceneryMeshes {
        var out = SceneryMeshes()
        for z: Float in [-1.35, 1.35] { out.iron.append(.tube([0.06, -0.3, z], [0.06, 3.4, z], radius: 0.06, sides: 6)) }
        out.paint.append(.box([0, 2.5, 0], size: [0.05, 1.5, 3.2]))
        for (y, z, size) in [(Float(3.22), Float(0), SIMD3<Float>(0.06, 0.08, 3.2)), (1.78, 0, [0.06, 0.08, 3.2]),
                             (2.5, -1.57, [0.06, 1.5, 0.08]), (2.5, 1.57, [0.06, 1.5, 0.08])] {
            out.climbPaint.append(.box([-0.005, y, z], size: size))
        }
        out.climbPaint.append(.loft([[-0.03, 2.5, -1.0], [-0.05, 2.5, -1.0]], radii: [[0.42, 0.42], [0.42, 0.42]], sides: 18))
        var peak = WorldMesh()
        let n = SIMD3<Float>(-1, 0, 0)
        let ids = [SIMD3<Float>(-0.06, 2.24, -1.32), [-0.06, 2.24, -0.68], [-0.06, 2.72, -0.98]].map { peak.vertex($0, n) }
        peak.triangle(ids[0], ids[2], ids[1])
        out.paint.append(peak)
        return out
    }

    /// Where a pass sign's altitude goes on its face.
    static let passSignFace = (centre: SIMD3<Float>(-0.03, 2.5, 0.35), height: Float(0.62))

    /// A 4 m run of ploughed snow wall, a metre high (placed stretched to its height): a sheer cut face toward the
    /// road at -z from below the verge, a rounded crest, and its back running 4.6 m down into the snowfield. Runs
    /// overlap by 0.8 m so a row of them reads as one wall; the caps close it where the plough left a gap.
    private static func snowWall() -> SceneryMeshes {
        let profile: [SIMD2<Float>] = [[0, -0.4], [0, 0.8], [0.06, 0.9], [0.2, 0.97], [0.45, 1], [0.8, 0.97], [1.3, 0.86],
                                       [2.0, 0.64], [2.9, 0.36], [3.8, 0.08], [4.6, -0.4]]  // (z, y)
        let half: Float = 2.0
        var wall = WorldMesh()
        func normal(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD3<Float> { simd_normalize(SIMD3(0, b.x - a.x, a.y - b.y)) }
        // The cut face flat, its edge crisp; the crest and back smooth, one normal per profile point.
        let crest = Array(profile.dropFirst())
        let last = crest.count - 1
        let normals = crest.indices.map { k in
            simd_normalize(normal(crest[max(0, k - 1)], crest[max(1, k)]) + normal(crest[min(k, last - 1)], crest[min(k + 1, last)]))
        }
        let face = [SIMD3<Float>(-half, profile[0].y, 0), [-half, profile[1].y, 0], [half, profile[1].y, 0], [half, profile[0].y, 0]]
            .map { wall.vertex($0, [0, 0, -1]) }
        wall.triangle(face[0], face[1], face[2])
        wall.triangle(face[0], face[2], face[3])
        let left = crest.indices.map { wall.vertex([-half, crest[$0].y, crest[$0].x], normals[$0]) }
        let right = crest.indices.map { wall.vertex([half, crest[$0].y, crest[$0].x], normals[$0]) }
        for k in 0..<(crest.count - 1) {
            wall.triangle(left[k], left[k + 1], right[k + 1])
            wall.triangle(left[k], right[k + 1], right[k])
        }
        for end: Float in [-1, 1] {
            let ids = profile.map { wall.vertex([end * half, $0.y, $0.x], [end, 0, 0]) }
            for k in 1..<(ids.count - 1) {
                if end > 0 { wall.triangle(ids[0], ids[k], ids[k + 1]) } else { wall.triangle(ids[0], ids[k + 1], ids[k]) }
            }
        }
        var out = SceneryMeshes()
        out.paint.append(wall)
        return out
    }

    /// The summit's weather station: a two-storey block, a white drum tower with a gallery, and a lattice mast banded
    /// red and white with dishes on it. A landmark from far down the climb; its door faces -x.
    static let summitTower: SceneryMeshes = {
        var out = SceneryMeshes()
        out.wall.append(.box([4, 3.5, 0], size: [18, 8, 13]))
        out.rock.append(.box([4, -0.6, 0], size: [18.4, 2, 13.4]))
        for side: Float in [-1, 1] {
            let face = Facade(origin: [4, 0, side * 6.5], normal: [0, 0, side], right: [side, 0, 0])
            for along in stride(from: Float(-7), through: 7, by: 2.8) {
                for y: Float in [1.6, 4.8] { out.glass.append(face.box(along, y, wide: 1.4, tall: 1.2, deep: 0.06, out: -0.01)) }
            }
        }
        out.wall.append(.loft([[-3, 7, 0], [-3, 26, 0]], radii: [[4.4, 4.4], [3.8, 3.8]], sides: 20))
        out.iron.append(.loft([[-3, 26, 0], [-3, 26.4, 0]], radii: [[5.2, 5.2], [5.2, 5.2]], sides: 20))
        out.glass.append(.loft([[-3, 26.4, 0], [-3, 28.6, 0]], radii: [[3.9, 3.9], [3.9, 3.9]], sides: 20))
        out.wall.append(.ellipsoid([-3, 29.4, 0], radii: [4.1, 2.2, 4.1], rings: 6, segments: 18))
        for band in 0..<8 {
            let y = 31 + Float(band) * 2.6, r = 0.75 - Float(band) * 0.06
            let piece = WorldMesh.loft([[-3, y, 0], [-3, y + 2.6, 0]], radii: [[r, r], [r - 0.06, r - 0.06]], sides: 8)
            if band % 2 == 0 { out.climbPaint.append(piece) } else { out.paint.append(piece) }
        }
        for (y, turn) in [(Float(34), Float(0.4)), (38.5, 2.6)] {
            let c = SIMD3<Float>(-3 + cos(turn) * 0.9, y, sin(turn) * 0.9)
            out.paint.append(.ellipsoid(c, radii: [0.9, 0.9, 0.25], rings: 4, segments: 12))
        }
        out.iron.append(.tube([-3, 51.8, 0], [-3, 56, 0], radius: 0.08, sides: 6))
        return out
    }()
}
