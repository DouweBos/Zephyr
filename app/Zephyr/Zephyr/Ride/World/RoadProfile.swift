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

    /// A country lane: two narrow lanes to 3 m, then a grass verge falling away; no kerbs, no cycle lanes.
    static let lanePaved: [Column] = [(1.5, 0), (2.93, 0), (3.0, 0.02), (3.25, 0.06), (3.6, 0.14), (4.1, 0.22), (4.6, 0.28),
                                      (5.2, 0.32)]

    /// Setts or klinkers through a village on a lane: a kerb at 3 m and a narrow footpath.
    static let laneKerbed: [Column] = [(1.2, 0.02), (2.4, 0.04), (2.93, 0.02), (2.95, -0.1), (3.22, -0.1), (3.25, -0.07),
                                       (4.4, -0.07), (4.8, 0.3)]

    /// A narrow lane, about 4 m of tarmac with no lines, fraying into a grass verge.
    static let narrowLane: [Column] = [(1.0, 0), (2.05, 0), (2.15, 0.03), (2.5, 0.08), (3.0, 0.16), (3.6, 0.24), (4.2, 0.3),
                                       (4.8, 0.34)]

    /// Setts on a narrow lane out of town: crowned, no kerb, the stones giving way to the verge.
    static let narrowSetts: [Column] = [(1.0, 0.03), (2.05, 0.0), (2.15, 0.03), (2.5, 0.08), (3.0, 0.16), (3.6, 0.24), (4.2, 0.3),
                                        (4.8, 0.34)]

    /// A mountain pass: 5.8 m of tarmac, a gravel shoulder and the slope beyond (the ground fit cuts or banks it).
    static let pass: [Column] = [(1.4, 0), (2.85, 0), (2.92, 0.02), (3.3, 0.06), (3.7, 0.12), (4.2, 0.2), (4.7, 0.26), (5.2, 0.3)]

    /// A coast road: 6.6 m of tarmac, a gravel shoulder where the wall or rail stands.
    static let coast: [Column] = [(1.6, 0), (3.25, 0), (3.32, 0.02), (3.7, 0.05), (4.1, 0.1), (4.6, 0.18), (5.1, 0.25), (5.6, 0.3)]

    /// A road on a dyke's crest, 5.8 m with a red strip along each edge, grass falling away either side.
    static let dyke: [Column] = [(1.4, 0), (2.85, 0), (2.95, 0.03), (3.3, 0.1), (3.8, 0.2), (4.4, 0.32), (5.0, 0.45), (5.8, 0.6)]

    /// A polder road's fietspad side: the carriageway, a grass verge sunk under the ground's turf, then the two-way path
    /// standing a few centimetres proud of the grass, and its edge.
    static let polderPath: [Column] = {
        let path = RoadClass.polderPathM
        return [(1.5, 0), (2.93, 0), (3.0, 0.02), (3.5, 0.3), (path.lowerBound - 0.3, 0.3), (path.lowerBound, 0.07),
                (path.upperBound, 0.07), (path.upperBound + 0.4, 0.3)]
    }()

    /// A gravel track 4.2 m wide, its loose edge slipping under the verge: no kerbs, no paint.
    static let gravel: [Column] = [(0.7, 0), (1.5, 0.01), (2.1, 0.03), (2.5, 0.08), (2.9, 0.16), (3.4, 0.24), (4.0, 0.3),
                                   (4.6, 0.34)]

    /// A deck of planks 4.6 m wide at the road's height (the riders ride on it), edged by a beam, over marsh water
    /// 60 cm below; the sunken ground beside it slopes up out of the water to the reeds.
    static let boardwalk: [Column] = [(1.0, 0), (2.15, 0), (2.3, 0), (2.34, 0.12), (2.42, 0.6), (4.6, 0.6), (5.6, 0.62),
                                      (6.6, 0.85)]

    /// Width of the deck to the outside of its beam: where the posts and rails stand.
    static let boardwalkEdge = 2.3

    static func right(_ surface: RoadSurface, roadClass: RoadClass = .boulevard) -> [Column] {
        if roadClass == .polder, surface == .asphalt || surface == .worn { return polderPath }
        return left(surface, roadClass: roadClass)
    }

    /// The left half, mirrored: as the right but for a polder road's fietspad, which runs on its right only.
    static func left(_ surface: RoadSurface, roadClass: RoadClass = .boulevard) -> [Column] {
        switch surface {
        case .gravel: gravel
        case .boardwalk: boardwalk
        case .asphalt, .worn: tarmac(roadClass)
        case .bricks: roadClass == .boulevard ? paved : roadClass == .country || roadClass == .polder ? laneKerbed : narrowSetts
        case .cobbles: roadClass == .boulevard ? cobbled : roadClass == .country || roadClass == .polder ? laneKerbed : narrowSetts
        }
    }

    private static func tarmac(_ roadClass: RoadClass) -> [Column] {
        switch roadClass {
        case .boulevard: paved
        case .country, .polder: lanePaved
        case .lane: narrowLane
        case .pass: pass
        case .coast: coast
        case .dyke: dyke
        }
    }

    /// The whole cross-section, left edge to right edge through the centre.
    static func across(_ surface: RoadSurface, roadClass: RoadClass = .boulevard) -> [Column] {
        let left = left(surface, roadClass: roadClass)
        return left.reversed().map { (-$0.offset, $0.drop) } + [(0, 0)] + right(surface, roadClass: roadClass)
    }

    /// The class a stretch is drawn as: a village's paving widens a narrower road to a kerbed street.
    static func drawnClass(_ road: Road, at along: Double) -> RoadClass {
        guard road.roadClass != .boulevard, let stretch = road.stretch(at: along) else { return road.roadClass }
        let paving = stretch.surface == .cobbles || stretch.surface == .bricks
        return paving && stretch.halfWidth >= RoadClass.country.halfWidth - 0.05 ? .country : road.roadClass
    }

    /// Cross-sections averaged over 20 m either side, so the road narrows, the kerbs rise and the deck lifts as a ramp
    /// rather than a step.
    static func blended(_ road: Road, at along: Double) -> [Column] {
        let samples = [-20.0, -10, 0, 10, 20].map { across(road.surface(at: along + $0), roadClass: drawnClass(road, at: along + $0)) }
        let n = Double(samples.count)
        return samples[0].indices.map { c in
            (samples.map(\.[c].offset).reduce(0, +) / n, samples.map(\.[c].drop).reduce(0, +) / n)
        }
    }

    /// uv.x for a vertex: the offset across (clamped to the road's width) plus 20 per surface and 160 per class.
    static func packedU(offset: Double, surface: RoadSurface, roadClass: RoadClass = .boulevard) -> Float {
        Float(max(-9.5, min(9.5, offset)) + 20 * Double(Int(surface.rawValue) + 8 * roadClass.index))
    }

    struct Packed {
        let offset: Float
        let surface: RoadSurface
        let roadClass: RoadClass
    }

    /// The inverse of `packedU`, as the shaders do it.
    static func unpack(_ u: Float) -> Packed {
        let index = Int(((u + 10) / 20).rounded(.down))
        return Packed(offset: u - 20 * Float(index), surface: RoadSurface(rawValue: UInt8(max(0, index % 8))) ?? .asphalt,
                      roadClass: RoadClass.allCases[min(RoadClass.allCases.count - 1, max(0, index / 8))])
    }
}
