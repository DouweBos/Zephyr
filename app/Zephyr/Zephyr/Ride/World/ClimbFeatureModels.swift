// Ride/World/ClimbFeatureModels.swift
// Zephyr
//
// The climbs' one-offs, Zephyr's own designs: a café terrace under parasols, a pass sign and banks of snow cut back
// from the road; the alpine chapel and the Ventoux-style weather station are modelled (world/assets/models/buildings).
// Fronts face -x (toward riders coming, as `facingRiders` places them) unless noted.

import simd
import ZephyrKit

nonisolated extension Scenery {
    enum ClimbFeature: Int, CaseIterable, Sendable {
        case chapel, terrace, passSign
    }

    /// The chapel is modelled (world/assets/models/buildings/alpine_chapel).
    static let climbFeatures: [SceneryMeshes] = [modelled, cafeTerrace(), passSign()]
    /// The Stelvio's ploughed snow wall, one run of it (`snowWall()`).
    static let snowBanks: [SceneryMeshes] = [snowWall()]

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

}
