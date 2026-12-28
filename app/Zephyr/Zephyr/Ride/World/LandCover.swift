// Ride/World/LandCover.swift
// Zephyr
//
// Aeolia's regions as a picture the terrain shader paints from: sand on the dunes, peat and reed in the marsh, heather
// on the heath and bare soil between the vines; and a second picture of the open lakeshore (red), kept to short grass so
// the lake shows from its road, and the harbours' paved quaysides (green). One texel per cell of the design's grid,
// sent once when Zephyr World connects.

import Foundation
import Metal
import RealityKit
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

        func quayside(x: Double, y: Double) -> Double {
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
                shore[(j * width + i) * 4 + 1] = byte(IslandTerrain.quayside(x: x, y: y))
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

    /// The picture's south-west corner and size in metres, texel edges included, as the terrain shader maps it.
    nonisolated static var rect: SIMD4<Float> {
        let e = IslandTerrain.extent, step = IslandTerrain.gridStep, size = size
        return SIMD4(Float(e.minX - step / 2), Float(e.minY - step / 2), Float(Double(size.width) * step), Float(Double(size.height) * step))
    }
}

/// The land cover's two layers as the terrain's textures: blank (plain meadow) at first, painted once the picture,
/// a couple of seconds' work, is ready off the main thread.
@MainActor
final class LandCoverTextures {
    let regions: TextureResource?, shore: TextureResource?
    private let layers: [LowLevelTexture]
    private(set) var painting: Task<Void, Never>?

    init() {
        let size = LandCover.size
        var descriptor = LowLevelTexture.Descriptor()
        descriptor.textureType = .type2D
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = size.width
        descriptor.height = size.height
        descriptor.textureUsage = [.shaderRead]
        layers = (0..<2).compactMap { _ in try? LowLevelTexture(descriptor: descriptor) }
        regions = layers.first.flatMap { try? TextureResource(from: $0) }
        shore = layers.dropFirst().first.flatMap { try? TextureResource(from: $0) }
        upload([UInt8](repeating: 0, count: size.width * size.height * 4), [UInt8](repeating: 0, count: size.width * size.height * 4))
        painting = Task { [weak self] in
            let picture = await Task.detached(priority: .utility) { LandCover.aeolia }.value
            self?.upload(picture.texels, picture.shore)
        }
    }

    private func upload(_ texels: [UInt8], _ shore: [UInt8]) {
        let size = LandCover.size
        guard layers.count == 2, let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let commands = queue.makeCommandBuffer() else { return }
        for (layer, bytes) in zip(layers, [texels, shore]) {
            guard let buffer = bytes.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: bytes.count) }) else { continue }
            let target = layer.replace(using: commands)
            guard let blit = commands.makeBlitCommandEncoder() else { continue }
            blit.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: size.width * 4, sourceBytesPerImage: bytes.count,
                      sourceSize: MTLSize(width: size.width, height: size.height, depth: 1), to: target, destinationSlice: 0,
                      destinationLevel: 0, destinationOrigin: MTLOrigin())
            blit.endEncoding()
        }
        commands.commit()
    }
}
