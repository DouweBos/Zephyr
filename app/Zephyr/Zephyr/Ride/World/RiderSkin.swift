// Ride/World/RiderSkin.swift
// Zephyr
//
// Zephyr World's skin.gdshader baked into a rider's skin texture once, as dressed: the photographed skin tinted to the
// rider's tone, with make_rider.py's face map (rider_face_N.png: its alpha moved to green) adding redder lips (r),
// paler bands where the kit rides up (g) and men's stubble along the jaw (b) in their hair's colour.

import CoreGraphics
import Foundation
import ImageIO
import RealityKit

enum RiderSkin {
    struct Marks: Hashable {
        /// Which body's face map (bodies.json's order).
        var face: Int
        /// 0 for none, to a few days' growth at 0.75.
        var stubble: Float
        /// sRGB.
        var stubbleColour: SIMD3<Float>
    }

    /// rider_body.gd's stubble by the rider's place in the bunch.
    nonisolated static func stubble(_ index: Int) -> Float { [0.35, 0.75, 0.15, 0.55][index % 4] }

    private static var cache: [String: TextureResource] = [:]

    /// The photographed skin `name` tinted (sRGB ratio, applied to linear as skin.gdshader does) with the marks.
    @MainActor
    static func texture(_ name: String, tint: SIMD3<Float>, marks: Marks) -> TextureResource? {
        let key = "\(name) \(tint) \(marks)"
        if let cached = cache[key] { return cached }
        guard let skin = image("rider_skin_" + name, ext: "jpg"),
              let baked = composite(skin: skin, face: image("rider_face_\(marks.face)", ext: "png"), tint: tint, marks: marks),
              let texture = try? TextureResource(image: baked, withName: key, options: .init(semantic: .color))
        else { return nil }
        cache[key] = texture
        return texture
    }

    nonisolated static func image(_ name: String, ext: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// skin.gdshader's albedo: tan lines, lips and stubble mixed in linear light over the tinted skin.
    nonisolated static func composite(skin: CGImage, face: CGImage?, tint: SIMD3<Float>, marks: Marks) -> CGImage? {
        let width = skin.width, height = skin.height
        guard var pixels = rgba(skin, width: width, height: height) else { return nil }
        let map = face.flatMap { rgba($0, width: width, height: height) }
        let decode = (0..<256).map { linear(Float($0) / 255) }
        let stubbleColour = SIMD3(linear(marks.stubbleColour.x), linear(marks.stubbleColour.y), linear(marks.stubbleColour.z))
        for i in 0..<width * height {
            let at = i * 4
            var c = SIMD3(decode[Int(pixels[at])], decode[Int(pixels[at + 1])], decode[Int(pixels[at + 2])]) * tint
            if let map {
                let lips = Float(map[at]) / 255, jaw = Float(map[at + 2]) / 255, tan = Float(map[at + 1]) / 255
                // Out of the sun the skin is lighter and pinker.
                let pale = simd_min(c * SIMD3(1.45, 1.35, 1.3) + SIMD3(0.04, 0.025, 0.02), SIMD3(repeating: 1))
                c = simd_mix(c, pale, SIMD3(repeating: tan * 0.6))
                c = simd_mix(c, c * SIMD3(1.05, 0.62, 0.6), SIMD3(repeating: lips * 0.6))
                // skin.gdshader's dots are finer than a texel: their mean density, with a little grain.
                let dots = 0.25 + 0.4 * grain(i)
                c = simd_mix(c, stubbleColour, SIMD3(repeating: jaw * marks.stubble * (0.35 + 0.4 * dots)))
            }
            for k in 0..<3 { pixels[at + k] = UInt8(max(0, min(255, (encode(c[k]) * 255).rounded()))) }
        }
        return WorldMaterials.rgbaImageNonisolated(pixels, width: width, height: height)
    }

    nonisolated private static func rgba(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        // In the image's own space, so the face map's values arrive unconverted.
        guard let space = image.colorSpace?.model == .rgb ? image.colorSpace : CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? bytes : nil
    }

    nonisolated private static func grain(_ i: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: i) &* 2_654_435_761
        h ^= h >> 15
        return Float(h & 0xFFFF) / 65535
    }

    nonisolated private static func linear(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    nonisolated private static func encode(_ v: Float) -> Float { v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
}
