// Ride/World/RoadProfile.swift
// Zephyr
//
// Each surface's cross-section, metres from the centre line (right half, mirrored), and how a road mesh vertex
// carries its surface to the shaders: packed into uv.x beside the offset across, so neither renderer needs a new
// vertex attribute.

import Foundation
import ZephyrKit

nonisolated enum RoadProfile {
    /// One column of a cross-section: metres from the centre and how far below the road line (negative is raised).
    typealias Column = (offset: Double, drop: Double)

    /// Asphalt, rough asphalt and bricks: lanes, a low concrete kerb outside each cycle lane, a footpath, the bevel.
    static let paved: [Column] = {
        let hw = WorldMap.roadHalfWidth
        return [(3, 0), (hw - 0.07, 0), (hw - 0.05, -0.1), (hw + 0.22, -0.1), (hw + 0.25, -0.07), (hw + 2.28, -0.07),
                (hw + 2.32, 0.05), (hw + 2.7, 0.3)]
    }()

    /// Setts crowned to the middle and falling to a gutter at the kerb.
    static let cobbled: [Column] = {
        let hw = WorldMap.roadHalfWidth
        return [(2.0, 0.025), (4.3, 0.07), (hw - 0.07, 0.03), (hw - 0.05, -0.1), (hw + 0.22, -0.1), (hw + 0.25, -0.07),
                (hw + 2.28, -0.07), (hw + 2.7, 0.3)]
    }()

    /// Packed gravel wide enough for the riders' line, with a soft shoulder that slips under the verge: no kerbs, no paint.
    static let gravel: [Column] = [(1.5, 0.01), (3.0, 0.02), (4.0, 0.04), (4.6, 0.08), (5.2, 0.17), (6.0, 0.3), (6.6, 0.38),
                                   (7.3, 0.45)]

    /// A deck of planks at the road's height (the riders ride on it), edged by raised beams, the marsh falling away.
    static let boardwalk: [Column] = [(2.0, 0), (4.45, 0), (4.5, -0.1), (4.7, -0.1), (4.75, 0.1), (5.2, 0.35),
                                      (6.2, 0.45), (7.3, 0.5)]

    static func right(_ surface: RoadSurface) -> [Column] {
        switch surface {
        case .asphalt, .worn, .bricks: paved
        case .cobbles: cobbled
        case .gravel: gravel
        case .boardwalk: boardwalk
        }
    }

    /// The whole cross-section, left edge to right edge through the centre.
    static func across(_ surface: RoadSurface) -> [Column] {
        let right = right(surface)
        return right.reversed().map { (-$0.offset, $0.drop) } + [(0, 0)] + right
    }

    /// Cross-sections averaged over a few metres either side, so the kerbs rise and the deck lifts as a ramp rather than a step.
    static func blended(_ road: Road, at along: Double) -> [Column] {
        let samples = [-3.0, 0, 3.0].map { across(road.surface(at: along + $0)) }
        return samples[0].indices.map { c in
            (samples.map(\.[c].offset).reduce(0, +) / 3, samples.map(\.[c].drop).reduce(0, +) / 3)
        }
    }

    /// uv.x for a vertex: the offset across (clamped to the road's width) plus 20 per surface.
    static func packedU(offset: Double, surface: RoadSurface) -> Float {
        Float(max(-7.2, min(7.2, offset)) + 20 * Double(surface.rawValue))
    }

    /// The inverse of `packedU`, as the shaders do it.
    static func unpack(_ u: Float) -> (offset: Float, surface: RoadSurface) {
        let index = Int(((u + 10) / 20).rounded(.down))
        return (u - 20 * Float(index), RoadSurface(rawValue: UInt8(max(0, index))) ?? .asphalt)
    }
}
