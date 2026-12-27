// Ride/World/AeoliaBridges.swift
// Zephyr
//
// Aeolia's own crossings: a stone bridge wherever a road crosses a river, canal or brook (a deck, parapets, abutments
// and piers in the water on the longer spans), and the avalanche gallery near the top of the Col du Vent's south side.

import Foundation
import simd
import ZephyrKit

nonisolated extension Scenery {
    static func aeoliaBridges(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for road in map.roads where !road.bridges.isEmpty && map.decks[road.id] == nil {
            for span in road.bridges { bridge(road, span: span, key: key, into: &out) }
        }
        gallery(key, map: map, into: &out)
    }

    private static func deckPoint(_ road: Road, _ metres: Double, across: Double = 0, lift: Double = 0) -> SIMD3<Float> {
        let p = point(on: road, at: metres)
        return SIMD3(Float(p.x + sin(p.heading) * across), Float(p.elevation + lift), Float(-(p.y - cos(p.heading) * across)))
    }

    private static func bridge(_ road: Road, span: ClosedRange<Double>, key: TileKey, into out: inout SceneryMeshes) {
        let hw = road.halfWidth, length = span.upperBound - span.lowerBound
        let marks = Array(stride(from: span.lowerBound, through: span.upperBound, by: min(5, length / 2)))
        guard marks.contains(where: { inTile(deckPoint(road, $0), key) }) else { return }
        for (a, b) in zip(marks, marks.dropFirst()) where inTile(deckPoint(road, a), key) {
            out.place(.deck, variant: 1, stoneBlock,
                      transform: beam(deckPoint(road, a, lift: -0.05), deckPoint(road, b, lift: -0.05), width: Float(hw * 2 + 1.2), depth: 0.9))
            for side in [-1.0, 1.0] {
                out.place(.deck, variant: 1, stoneBlock,
                          transform: beam(deckPoint(road, a, across: side * (hw + 0.45), lift: 0.95),
                                          deckPoint(road, b, across: side * (hw + 0.45), lift: 0.95), width: 0.4, depth: 0.95))
            }
        }
        let heading = Float(point(on: road, at: span.lowerBound).heading)
        // Abutments at each end, and piers standing in the water every 12 m or so on the longer spans.
        let piers = length > 26 ? (1..<Int(length / 12)).map { span.lowerBound + length * Double($0) / Double(Int(length / 12)) } : []
        for (metres, along) in [(span.lowerBound, 2.4), (span.upperBound, 2.4)] + piers.map({ ($0, 1.4) }) {
            let top = deckPoint(road, metres, lift: -0.9)
            guard inTile(top, key) else { continue }
            out.place(.pier, variant: 1, stoneBlock,
                      transform: column(SIMD3(top.x, top.y - 6, top.z), top, heading: heading, along: Float(along), across: Float(hw * 2 + 1.6)))
        }
    }

    struct Gallery {
        let road: Road
        let start: Double, end: Double
        /// The side the slope rises on: 1 right of travel, -1 left.
        let uphill: Double
    }

    /// Where the gallery stands: the Col du Vent's south side, its longest stretch above 560 m cut into rising ground.
    static func galleryStretch(map: WorldMap) -> Gallery? {
        guard let road = map.roads.first(where: { $0.name == "Col du Vent, south side" }) else { return nil }
        let bends = road.hairpins.map { Double($0.index) * Route.spacing }
        var best: Gallery?, run: (start: Double, side: Double)?
        for metres in stride(from: 100, to: road.lengthM - 200, by: 10) {
            let p = point(on: road, at: metres), off = road.halfWidth + 22
            let rise = [1.0, -1.0].map { side in
                map.height(x: p.x + sin(p.heading) * side * off, y: p.y - cos(p.heading) * side * off) - p.elevation
            }
            let side = rise[0] > rise[1] ? 1.0 : -1.0
            guard p.elevation > 560, max(rise[0], rise[1]) > 4, min(rise[0], rise[1]) < 0, bends.allSatisfy({ abs($0 - metres) > 60 })
            else { run = nil; continue }
            if run?.side != side { run = (metres, side) }
            if let r = run, metres - r.start > (best.map { $0.end - $0.start } ?? 0) {
                best = Gallery(road: road, start: r.start, end: metres, uphill: side)
            }
        }
        guard let best, best.end - best.start >= 80 else { return nil }
        return Gallery(road: road, start: best.start, end: min(best.end, best.start + 220), uphill: best.uphill)
    }

    static let galleryCache = galleryStretch(map: .aeolia)

    /// A concrete roof over the road against the uphill slope: a wall on that side, pillars along the drop, a portal
    /// at each end, so snow and rock slide over it.
    private static func gallery(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        guard key.level <= 1, let g = galleryCache else { return }
        let hw = g.road.halfWidth, road = g.road
        for metres in stride(from: g.start, to: g.end, by: 6) {
            let next = min(g.end, metres + 6)
            guard inTile(deckPoint(road, metres), key) else { continue }
            // The roof, 5.2 m clear, from beyond the wall to past the pillars.
            out.place(.deck, variant: 0, concreteBlock,
                      transform: beam(deckPoint(road, metres, lift: 5.9), deckPoint(road, next, lift: 5.9), width: Float(hw * 2 + 3.4), depth: 0.7))
            let wall = deckPoint(road, metres, across: g.uphill * (hw + 1.1)), wallNext = deckPoint(road, next, across: g.uphill * (hw + 1.1))
            out.place(.deck, variant: 0, concreteBlock,
                      transform: beam(wall + [0, 5.3, 0], wallNext + [0, 5.3, 0], width: 0.8, depth: 5.8))
            let pillar = deckPoint(road, metres, across: -g.uphill * (hw + 1.0), lift: -0.6)
            out.place(.pier, variant: 0, concreteBlock,
                      transform: column(pillar, pillar + [0, 5.9, 0], heading: Float(point(on: road, at: metres).heading), along: 0.7, across: 0.7))
        }
        for metres in [g.start, g.end] where inTile(deckPoint(road, metres), key) {
            // The portal: a deeper lintel and a thicker head over the opening.
            out.place(.deck, variant: 1, stoneBlock,
                      transform: beam(deckPoint(road, metres, across: -(hw + 1.6), lift: 6.9), deckPoint(road, metres, across: hw + 1.6, lift: 6.9),
                                      width: 1.2, depth: 1.5))
        }
    }
}
