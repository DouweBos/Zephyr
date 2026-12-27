// Ride/World/SegmentModels.swift
// Zephyr
//
// Segment furniture: the distance-to-go boards in the verge, and the lines painted across the road at a segment's
// start (white) and finish (chequered). Built along x (the way it's ridden), +z to the rider's right.

import simd
import ZephyrKit

nonisolated extension Scenery {
    /// Half-widths the lines come in: a main road, a lane, a gravel track or the boardwalk.
    static let lineSpans: [Float] = [4.6, 3.0, 2.2]
    static let startLines = lineSpans.map { line(span: $0, chequered: false) }
    static let finishLines = lineSpans.map { line(span: $0, chequered: true) }
    /// One per `Landmark.boardMetres`.
    static let segmentBoards = Landmark.boardMetres.map(board)

    /// A band across the road, just proud of it so it never flickers into the asphalt.
    static func line(span: Float, chequered: Bool) -> SceneryMeshes {
        var out = SceneryMeshes()
        let y: Float = 0.05, depth: Float = chequered ? 0.8 : 0.5
        guard chequered else {
            out.paint.append(.box([0, y, 0], size: [depth, 0.03, span * 2]))
            return out
        }
        let squares = max(2, Int(span * 2 / 0.4)), side = span * 2 / Float(squares)
        for k in 0..<squares {
            for row in 0..<2 {
                let center = SIMD3<Float>(Float(row) * depth / 2 - depth / 4, y, (Float(k) + 0.5) * side - span)
                let size = SIMD3<Float>(depth / 2, 0.03, side)
                if (k + row) % 2 == 0 { out.paint.append(.box(center, size: size)) } else { out.iron.append(.box(center, size: size)) }
            }
        }
        return out
    }

    /// A white board on two posts, facing the riders coming up to it, its metres in dark seven-segment digits.
    static func board(metres: Int) -> SceneryMeshes {
        var out = SceneryMeshes()
        let width: Float = 1.9, height: Float = 1.0, bottom: Float = 1.1
        for z in [-width / 2 + 0.15, width / 2 - 0.15] {
            out.iron.append(.tube([0.05, -0.3, z], [0.05, bottom + height, z], radius: 0.05, sides: 6))
        }
        out.paint.append(.box([0, bottom + height / 2, 0], size: [0.05, height, width]))
        let digits = Array(String(metres)), pitch: Float = 0.46
        for (k, digit) in digits.enumerated() {
            let z = (Float(k) - Float(digits.count - 1) / 2) * pitch
            sevenSegment(digit, into: &out.iron, at: [-0.04, bottom + height / 2, z])
        }
        return out
    }

    /// Lit segments for each digit: top, top right, bottom right, bottom, bottom left, top left, middle.
    static let segmentsLit: [Character: [Int]] = [
        "0": [0, 1, 2, 3, 4, 5], "1": [1, 2], "2": [0, 1, 6, 4, 3], "3": [0, 1, 6, 2, 3], "4": [5, 6, 1, 2],
        "5": [0, 5, 6, 2, 3], "6": [0, 5, 6, 4, 2, 3], "7": [0, 1, 2], "8": [0, 1, 2, 3, 4, 5, 6], "9": [0, 1, 2, 3, 5, 6]
    ]

    /// A digit 0.6 m tall on the board's face at `center`, read from -x.
    static func sevenSegment(_ digit: Character, into mesh: inout WorldMesh, at center: SIMD3<Float>) {
        let w: Float = 0.3, h: Float = 0.3, t: Float = 0.07
        // Bar centres (y, z), +z the reader's right; top, bottom and middle lie flat.
        let bars: [SIMD2<Float>] = [[h, 0], [h / 2, w / 2], [-h / 2, w / 2], [-h, 0], [-h / 2, -w / 2], [h / 2, -w / 2], [0, 0]]
        for index in segmentsLit[digit] ?? [] {
            let horizontal = [0, 3, 6].contains(index)
            mesh.append(.box(center + [0, bars[index].x, bars[index].y], size: horizontal ? [0.03, t, w] : [0.03, h, t]))
        }
    }
}
