// Ride/World/CompressedTexture.swift
// Zephyr
//
// The road and terrain photos as ASTC 4x4 with their mip chains (scripts/compress-textures.swift writes them as KTX),
// uploaded as they are so the GPU samples them compressed: a quarter of the memory and bandwidth of the decoded JPEGs.

import Foundation
import Metal
import RealityKit

@MainActor
enum CompressedTexture {
    private static let device = MTLCreateSystemDefaultDevice()
    private static let queue = device?.makeCommandQueue()

    /// `name`.ktx from the bundle, or nil where it's missing or the GPU can't sample ASTC.
    static func load(_ name: String, semantic: TextureResource.Semantic) -> TextureResource? {
        guard let device, let queue, device.supportsFamily(.apple2),
              let url = Bundle.main.url(forResource: name, withExtension: "ktx"),
              let data = try? Data(contentsOf: url), data.count > 64 else { return nil }
        func word(_ at: Int) -> Int { Int(data.subdata(in: at..<at + 4).withUnsafeBytes { $0.load(as: UInt32.self) }) }
        // KTX 1: width at 36, height at 40, mip levels at 56, key-value bytes at 60; then each level's size and blocks.
        let width = word(36), height = word(40), levels = max(1, word(56))
        var descriptor = LowLevelTexture.Descriptor()
        descriptor.textureType = .type2D
        descriptor.pixelFormat = semantic == .color ? .astc_4x4_srgb : .astc_4x4_ldr
        descriptor.width = width
        descriptor.height = height
        descriptor.mipmapLevelCount = levels
        descriptor.textureUsage = [.shaderRead]
        guard let texture = try? LowLevelTexture(descriptor: descriptor),
              let buffer = data.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: data.count) }),
              let commands = queue.makeCommandBuffer() else { return nil }
        let target = texture.replace(using: commands)
        guard let blit = commands.makeBlitCommandEncoder() else { return nil }
        var offset = 64 + word(60)
        for level in 0..<levels {
            let size = word(offset), w = max(1, width >> level), h = max(1, height >> level)
            let blocksWide = (w + 3) / 4, blocksHigh = (h + 3) / 4
            guard offset + 4 + size <= data.count, size == blocksWide * blocksHigh * 16 else { return nil }
            blit.copy(from: buffer, sourceOffset: offset + 4, sourceBytesPerRow: blocksWide * 16, sourceBytesPerImage: size,
                      sourceSize: MTLSize(width: w, height: h, depth: 1), to: target, destinationSlice: 0, destinationLevel: level,
                      destinationOrigin: MTLOrigin())
            offset += 4 + (size + 3) / 4 * 4
        }
        blit.endEncoding()
        commands.commit()
        return try? TextureResource(from: texture)
    }
}
