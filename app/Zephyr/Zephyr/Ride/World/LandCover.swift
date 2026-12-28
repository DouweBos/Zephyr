// Ride/World/LandCover.swift
// Zephyr
//
// Aeolia's regions as a picture Zephyr World's terrain shader paints from: sand on the dunes, peat and reed in the marsh, heather
// on the heath and bare soil between the vines; and a second picture of the open lakeshore (red), kept to short grass so
// the lake shows from its road, and the sea cliffs (green), bare rock down their faces. One texel per cell of the design's grid,
// sent once when Zephyr World connects.

import Foundation
import ZephyrKit

nonisolated enum LandCover {
    /// The biomes in the picture's red, green, blue and alpha.
    static let channels: [Biome] = [.dunes, .marsh, .heath, .vineyard]
    /// The lakeshore picture's red: full within this many metres of a lake's edge, fading out over the next 60.
    static let shoreM = 130.0

    struct Picture: Sendable {
        var minX: Double, minY: Double, step: Double
        var width: Int, height: Int
        /// Row by row from the south-west, four bytes a texel: the regions, then the lakeshore.
        var texels: [UInt8]
        var shore: [UInt8]

        func weight(_ biome: Biome, x: Double, y: Double) -> Double {
            guard let c = LandCover.channels.firstIndex(of: biome), let k = index(x, y) else { return 0 }
            return Double(texels[k * 4 + c]) / 255
        }

        func lakeshore(x: Double, y: Double) -> Double {
            guard let k = index(x, y) else { return 0 }
            return Double(shore[k * 4]) / 255
        }

        func seaCliff(x: Double, y: Double) -> Double {
            guard let k = index(x, y) else { return 0 }
            return Double(shore[k * 4 + 1]) / 255
        }

        private func index(_ x: Double, _ y: Double) -> Int? {
            let i = Int(((x - minX) / step).rounded()), j = Int(((y - minY) / step).rounded())
            guard (0..<width).contains(i), (0..<height).contains(j) else { return nil }
            return j * width + i
        }
    }

    static let aeolia: Picture = {
        let e = IslandTerrain.extent, step = IslandTerrain.gridStep
        let width = Int((e.maxX - e.minX) / step) + 1, height = Int((e.maxY - e.minY) / step) + 1
        var texels = [UInt8](repeating: 0, count: width * height * 4), shore = texels
        let byte = { (v: Double) in UInt8((min(1, max(0, v)) * 255).rounded()) }
        for j in 0..<height {
            for i in 0..<width {
                let x = e.minX + Double(i) * step, y = e.minY + Double(j) * step
                for (c, biome) in channels.enumerated() {
                    texels[(j * width + i) * 4 + c] = byte(IslandTerrain.cover(biome, x: x, y: y))
                }
                let out = IslandTerrain.lakeDistance(x: x, y: y, beyond: shoreM + 100)
                shore[(j * width + i) * 4] = byte(1 - (out - shoreM) / 60)
                shore[(j * width + i) * 4 + 1] = byte(IslandTerrain.seaCliff(x: x, y: y))
            }
        }
        return Picture(minX: e.minX, minY: e.minY, step: step, width: width, height: height, texels: texels, shore: shore)
    }()
}

nonisolated extension WorldLink {
    /// The land cover: its south-west corner and texel size in metres, its size in texels, then the regions' RGBA rows
    /// and the lakeshore's.
    static func landCover(_ picture: LandCover.Picture = LandCover.aeolia) -> Data {
        var out = Writer()
        out.floats([Float(picture.minX), Float(picture.minY), Float(picture.step)])
        out.u32(UInt32(picture.width))
        out.u32(UInt32(picture.height))
        out.data.append(contentsOf: picture.texels)
        out.data.append(contentsOf: picture.shore)
        return out.message(.landCover)
    }
}

extension LandCover {
    /// Aeolia's picture size, known without painting it.
    nonisolated static var size: (width: Int, height: Int) {
        let e = IslandTerrain.extent, step = IslandTerrain.gridStep
        return (Int((e.maxX - e.minX) / step) + 1, Int((e.maxY - e.minY) / step) + 1)
    }
}
