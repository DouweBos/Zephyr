// Components/MinimapGround.swift
// Zephyr
//
// The minimap's ground worked out on a grid of posts and blended between them: height, the relief it's shaded by,
// the land's colour and inland water. Aeolia's colour comes from its biomes; a climb island's, the classic climbs'
// and imported routes' alike, from its own land cover, its cells' edges warped so they don't read as squares.

import simd
import ZephyrKit

nonisolated struct MinimapGround {
    struct Sample {
        var height: Double
        /// What the shading reads: an island's real ground, so its shore doesn't shade as a cliff.
        var relief: Double
        var colour: SIMD3<Double>
        /// 1 on a river, canal or lake.
        var water: Double
    }

    let minX: Double, maxY: Double, step: Double
    let columns: Int, rows: Int
    private var posts: [Sample] = []

    /// Cover cells' edges wander this far, so 60 m cells read as fields and woods rather than squares.
    static let warpM = 30.0
    /// Each post's cover is the mean of a 3×3 of cells this far apart, so edges fade over about a cell.
    static let blurM = 35.0

    init(map: WorldMap, palette: MinimapBackdrop.Palette, detail: Bool, minX: Double, maxY: Double, step: Double, columns: Int,
         rows: Int) {
        self.minX = minX
        self.maxY = maxY
        self.step = step
        self.columns = columns
        self.rows = rows
        posts.reserveCapacity(columns * rows)
        for j in 0..<rows {
            for i in 0..<columns {
                posts.append(Self.post(map: map, palette: palette, detail: detail, x: minX + Double(i) * step, y: maxY - Double(j) * step))
            }
        }
    }

    private static func post(map: WorldMap, palette: MinimapBackdrop.Palette, detail: Bool, x: Double, y: Double) -> Sample {
        let h = map.terrain(x: x, y: y)
        let dried = simd_mix(palette.grass, palette.dry, SIMD3(repeating: min(1, max(0, h) / 600) * 0.6))
        if let island = map.island(x: x, y: y) {
            // Each cover cell blended with its neighbours over a wandering 3×3 kernel: soft, irregular edges.
            let wx = detail ? x + Noise.fbm(x / 160, y / 160, octaves: 2, seed: 0xC0E1) * warpM : x
            let wy = detail ? y + Noise.fbm(x / 160, y / 160, octaves: 2, seed: 0xC0E2) * warpM : y
            let taps = detail ? [-blurM, 0, blurM] : [0]
            // Fields and meadows: a patchwork rather than one flat green.
            let fields = detail ? 0.15 + (Noise.fbm(x / 420, y / 420, octaves: 2, seed: 0xF1E1) * 0.5 + 0.5) * 0.35 : 0.3
            var colour = SIMD3<Double>(repeating: 0), water = 0.0
            for dx in taps {
                for dy in taps {
                    let cover = island.cover(x: wx + dx, y: wy + dy)
                    colour += coverColour(cover, dried: dried, palette: palette, fields: fields)
                    water += cover == .water ? 1 : 0
                }
            }
            let n = Double(taps.count * taps.count)
            return Sample(height: h, relief: island.groundHeight(x: x, y: y) ?? h, colour: colour / n, water: water / n)
        }
        var colour = dried
        var water = 0.0
        if detail {
            water = IslandTerrain.waterLevel(x: x, y: y) != nil ? 1 : 0
            colour = simd_mix(colour, palette.field, SIMD3(repeating: IslandTerrain.polder(x: x, y: y) * 0.5))
            colour = simd_mix(colour, palette.forest, SIMD3(repeating: IslandTerrain.forest(x: x, y: y, elevationM: h) * 0.75))
        }
        colour = simd_mix(colour, palette.rock, SIMD3(repeating: min(1, max(0, (h - 900) / 700))))
        return Sample(height: h, relief: h, colour: colour, water: water)
    }

    private static func coverColour(_ cover: ClimbCover, dried: SIMD3<Double>, palette: MinimapBackdrop.Palette,
                                    fields: Double) -> SIMD3<Double> {
        switch cover {
        case .forest: return palette.forest
        case .rock: return palette.rock
        case .village: return simd_mix(dried, palette.village, SIMD3(repeating: 0.3))
        case .water: return palette.shallow
        case .grass, .unknown: return simd_mix(dried, palette.field, SIMD3(repeating: fields))
        }
    }

    /// Blended from the four posts round a point.
    func sample(x: Double, y: Double) -> Sample {
        let fx = min(Double(columns) - 1.001, max(0, (x - minX) / step)), fy = min(Double(rows) - 1.001, max(0, (maxY - y) / step))
        let i = Int(fx), j = Int(fy), tx = fx - Double(i), ty = fy - Double(j)
        let a = posts[j * columns + i], b = posts[j * columns + i + 1]
        let c = posts[(j + 1) * columns + i], d = posts[(j + 1) * columns + i + 1]
        func mix(_ p: Double, _ q: Double, _ r: Double, _ s: Double) -> Double { (p + (q - p) * tx) * (1 - ty) + (r + (s - r) * tx) * ty }
        let top = simd_mix(a.colour, b.colour, SIMD3(repeating: tx)), bottom = simd_mix(c.colour, d.colour, SIMD3(repeating: tx))
        return Sample(height: mix(a.height, b.height, c.height, d.height), relief: mix(a.relief, b.relief, c.relief, d.relief),
                      colour: simd_mix(top, bottom, SIMD3(repeating: ty)), water: mix(a.water, b.water, c.water, d.water))
    }
}
