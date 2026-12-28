// Ride/World/LandCover.swift
// Zephyr
//
// Aeolia's regions as a picture the terrain shader paints from: sand on the dunes, peat and reed in the marsh, heather
// on the heath and bare soil between the vines. One texel per cell of the design's grid, sent once when Zephyr World connects.

import Foundation
import ZephyrKit

nonisolated enum LandCover {
    /// The biomes in the picture's red, green, blue and alpha.
    static let channels: [Biome] = [.dunes, .marsh, .heath, .vineyard]

    struct Picture: Sendable {
        var minX: Double, minY: Double, step: Double
        var width: Int, height: Int
        /// Row by row from the south-west, four bytes a texel.
        var texels: [UInt8]

        func weight(_ biome: Biome, x: Double, y: Double) -> Double {
            guard let c = LandCover.channels.firstIndex(of: biome) else { return 0 }
            let i = Int(((x - minX) / step).rounded()), j = Int(((y - minY) / step).rounded())
            guard (0..<width).contains(i), (0..<height).contains(j) else { return 0 }
            return Double(texels[(j * width + i) * 4 + c]) / 255
        }
    }

    static let aeolia: Picture = {
        let e = IslandTerrain.extent, step = IslandTerrain.gridStep
        let width = Int((e.maxX - e.minX) / step) + 1, height = Int((e.maxY - e.minY) / step) + 1
        var texels = [UInt8](repeating: 0, count: width * height * 4)
        for j in 0..<height {
            for i in 0..<width {
                let x = e.minX + Double(i) * step, y = e.minY + Double(j) * step
                for (c, biome) in channels.enumerated() {
                    texels[(j * width + i) * 4 + c] = UInt8((min(1, max(0, IslandTerrain.cover(biome, x: x, y: y))) * 255).rounded())
                }
            }
        }
        return Picture(minX: e.minX, minY: e.minY, step: step, width: width, height: height, texels: texels)
    }()
}

nonisolated extension WorldLink {
    /// The land cover: its south-west corner and texel size in metres, its size in texels, then RGBA rows.
    static func landCover(_ picture: LandCover.Picture = LandCover.aeolia) -> Data {
        var out = Writer()
        out.floats([Float(picture.minX), Float(picture.minY), Float(picture.step)])
        out.u32(UInt32(picture.width))
        out.u32(UInt32(picture.height))
        out.data.append(contentsOf: picture.texels)
        return out.message(.landCover)
    }
}
