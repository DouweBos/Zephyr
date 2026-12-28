// Compresses the built-in world's road and terrain photos to ASTC 4x4 with their mip chains, as KTX files beside them,
// so a phone samples them compressed. ImageIO encodes one level per file; the levels are joined into one KTX here.
// Run from the repository root: swift scripts/compress-textures.swift
import CoreGraphics
import Foundation
import ImageIO

let folder = "app/Zephyr/Zephyr/Ride/World/Textures/"
let names = ["asphalt_diff", "asphalt_nor", "pavers_diff", "pavers_nor", "ground_diff", "rock_diff", "sand_diff"]

func level(_ image: CGImage, srgb: Bool) -> (header: Data, payload: Data) {
    let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString + ".ktx")
    defer { try? FileManager.default.removeItem(at: url) }
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "org.khronos.ktx" as CFString, 1, nil)!
    let props: [CFString: Any] = [kCGImagePropertyEncoder: kCGImagePropertyASTCEncoder, kCGImagePropertyASTCBlockSize: kCGImagePropertyASTCBlockSize4x4]
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    guard CGImageDestinationFinalize(dest), let data = try? Data(contentsOf: url) else { fatalError("encoding failed") }
    let keyValueBytes = Int(data.subdata(in: 60..<64).withUnsafeBytes { $0.load(as: UInt32.self) })
    return (data.prefix(64), data.suffix(from: 64 + keyValueBytes))
}

func halved(_ image: CGImage, srgb: Bool) -> CGImage {
    let w = max(1, image.width / 2), h = max(1, image.height / 2)
    let space = srgb ? CGColorSpace(name: CGColorSpace.sRGB)! : CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}

for name in names {
    let srgb = !name.hasSuffix("_nor")
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: folder + name + ".jpg") as CFURL, nil)!
    var image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    var header = Data(), body = Data(), count: UInt32 = 0
    while true {
        let encoded = level(image, srgb: srgb)
        if count == 0 { header = encoded.header }
        body.append(encoded.payload)
        count += 1
        if image.width <= 4 || image.height <= 4 { break }
        image = halved(image, srgb: srgb)
    }
    // numberOfMipmapLevels at 56, bytesOfKeyValueData at 60.
    header.replaceSubrange(56..<60, with: withUnsafeBytes(of: count.littleEndian) { Data($0) })
    header.replaceSubrange(60..<64, with: withUnsafeBytes(of: UInt32(0).littleEndian) { Data($0) })
    try! (header + body).write(to: URL(fileURLWithPath: folder + name + ".ktx"))
    print(name, count, "levels", header.count + body.count, "bytes")
}
