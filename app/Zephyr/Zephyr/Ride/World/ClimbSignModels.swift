// Ride/World/ClimbSignModels.swift
// Zephyr
//
// The classic climbs' signs, Zephyr's own designs: a white kilometre stone under a red rounded cap reading the
// kilometres to the top and the next kilometre's gradient, and a red-bordered hairpin plate with its number. Their
// numbers are placed glyph by glyph (`digits`), so every board shares a dozen models. Faces look down -x.

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    /// Glyphs 0 to 9 then "%", 1 m tall, standing just off the face at x = 0 and read from -x.
    static let digits: [SceneryMeshes] = (0...10).map(glyph)
    static let percentGlyph = 10

    private static func glyph(_ index: Int) -> SceneryMeshes {
        var out = SceneryMeshes()
        guard index < 10 else {
            // Two rings and the stroke between them.
            out.iron.append(.box([-0.015, 0.3, -0.16], size: [0.03, 0.22, 0.2]))
            out.iron.append(.box([-0.015, -0.3, 0.16], size: [0.03, 0.22, 0.2]))
            var stroke = simd_float4x4(simd_quatf(angle: -0.62, axis: [1, 0, 0]))
            stroke.columns.3 = [-0.015, 0, 0, 1]
            out.iron.append(.box([0, 0, 0], size: [0.03, 1.0, 0.1]), transform: stroke)
            return out
        }
        let digit = Character(String(index))
        let w: Float = 0.5, h: Float = 0.5, t: Float = 0.12
        let bars: [SIMD2<Float>] = [[h, 0], [h / 2, w / 2], [-h / 2, w / 2], [-h, 0], [-h / 2, -w / 2], [h / 2, -w / 2], [0, 0]]
        for bar in segmentsLit[digit] ?? [] {
            let flat = [0, 3, 6].contains(bar)
            out.iron.append(.box([-0.015, bars[bar].x, bars[bar].y], size: flat ? [0.03, t, w + t] : [0.03, h + t, t]))
        }
        return out
    }

    /// Each glyph's model and its transform in the world for `text` centred at `centre` on a face placed by `face`.
    static func glyphs(_ text: String, centre: SIMD3<Float>, height: Float, face: simd_float4x4) -> [(Int, simd_float4x4)] {
        let characters = Array(text), pitch = height * 0.72
        return characters.enumerated().compactMap { k, c in
            guard let index = c == "%" ? percentGlyph : c.wholeNumberValue else { return nil }
            var local = simd_float4x4(diagonal: [height, height, height, 1])
            local.columns.3 = SIMD4(centre + [0, 0, (Float(k) - Float(characters.count - 1) / 2) * pitch], 1)
            return (index, face * local)
        }
    }

    /// Places `text`'s glyphs on a sign.
    static func placeGlyphs(_ text: String, centre: SIMD3<Float>, height: Float, face: simd_float4x4, into out: inout SceneryMeshes) {
        for (index, transform) in glyphs(text, centre: centre, height: height, face: face) {
            out.place(.digit, variant: index, digits[index], transform: transform)
        }
    }

    /// A kilometre stone: 1.3 m of white slab on a stone plinth, a red cap rounded over its top.
    static let kilometreStone: SceneryMeshes = {
        var out = SceneryMeshes()
        out.rock.append(.box([0, -0.15, 0], size: [0.42, 0.5, 0.86]))
        out.paint.append(.box([0, 0.65, 0], size: [0.28, 1.3, 0.7]))
        out.climbPaint.append(.loft([[-0.15, 1.3, 0], [0.15, 1.3, 0]], radii: [[0.35, 0.35], [0.35, 0.35]], sides: 16))
        out.climbPaint.append(.box([0, 1.22, 0], size: [0.3, 0.16, 0.71]))
        // A dark rule between the kilometres and the gradient.
        out.iron.append(.box([-0.145, 0.72, 0], size: [0.01, 0.025, 0.5]))
        return out
    }()

    /// Where a kilometre stone's numbers sit on its face: the kilometres up top, the gradient below.
    static let kilometreFace = (km: (centre: SIMD3<Float>(-0.142, 0.98, 0), height: Float(0.3)),
                                grade: (centre: SIMD3<Float>(-0.142, 0.45, 0), height: Float(0.2)))

    /// A hairpin plate on two posts: white inside a red border, its number in the middle, big enough to read from the
    /// chase camera as the real ones are from the saddle.
    static let hairpinPlate: SceneryMeshes = {
        var out = SceneryMeshes()
        let width: Float = 1.7, height: Float = 1.3, y: Float = 2.1, band: Float = 0.11
        for z in [-width * 0.38, width * 0.38] { out.iron.append(.tube([0.04, -0.3, z], [0.04, y + height / 2 + 0.05, z], radius: 0.05, sides: 6)) }
        out.paint.append(.box([0, y, 0], size: [0.04, height, width]))
        for dy in [-1, 1] as [Float] { out.climbPaint.append(.box([-0.005, y + dy * (height - band) / 2, 0], size: [0.05, band, width])) }
        for dz in [-1, 1] as [Float] { out.climbPaint.append(.box([-0.005, y, dz * (width - band) / 2], size: [0.05, height, band])) }
        return out
    }()

    static let hairpinFace = (centre: SIMD3<Float>(-0.022, 2.1, 0), height: Float(0.85))
}
