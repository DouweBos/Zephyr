import CoreGraphics
import Foundation
import Testing
@testable import Zephyr

/// Zephyr World's skin marks baked into the built-in world's riders: stubble, lips and tan lines from the face map.
struct RiderSkinTests {
    @Test func menWearStubbleByTheirPlaceInTheBunchAndWomenNone() throws {
        #expect((0..<4).map(RiderSkin.stubble) == [0.35, 0.75, 0.15, 0.55])
        let skin = try #require(RiderSkin.image("rider_skin_young_caucasian_male", ext: "jpg"))
        let face = try #require(RiderSkin.image("rider_face_0", ext: "png"))
        func baked(_ stubble: Float) throws -> [UInt8] {
            let marks = RiderSkin.Marks(face: 0, stubble: stubble, stubbleColour: [0.05, 0.04, 0.03])
            return try bytes(try #require(RiderSkin.composite(skin: skin, face: face, tint: [1, 1, 1], marks: marks)))
        }
        let shaved = try baked(0), bearded = try baked(0.75), mask = try bytes(face)
        // Along the jaw (the map's blue) the stubbled skin is darker; away from it, the two match.
        var jaw = 0, darker = 0, elsewhere = 0, same = 0
        for i in stride(from: 0, to: mask.count, by: 4) {
            if mask[i + 2] > 200 {
                jaw += 1
                if Int(bearded[i]) < Int(shaved[i]) - 10 { darker += 1 }
            } else if mask[i + 2] == 0 {
                elsewhere += 1
                if bearded[i] == shaved[i] { same += 1 }
            }
        }
        #expect(jaw > 500 && darker == jaw)
        #expect(same == elsewhere)
    }

    private func bytes(_ image: CGImage) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(data: &out, width: image.width, height: image.height, bitsPerComponent: 8,
                                             bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return out
    }
}
