import CoreGraphics
import SwiftUI
import Testing
@testable import Zephyr

@MainActor
struct LoadingWorldCardTests {
    @Test func barAndLabelReadTheSamePercent() throws {
        let card = LoadingWorldCard(load: .building(0.728), title: "Col du Vent", startsWhenReady: false, start: {}, close: {})
        #expect(card.percent == 72)
        #expect(LoadingWorldCard(load: .starting, title: "", startsWhenReady: false, start: {}, close: {}).percent == nil)

        // The drawn bar fills to the label's percent, measured off a render.
        let width = 200
        let renderer = ImageRenderer(content: LoadBar(fraction: Double(try #require(card.percent)) / 100)
            .frame(width: CGFloat(width)).environment(\.colorScheme, .light))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let filled = try filledColumns(image)
        #expect(abs(Double(filled) / Double(width) - 0.72) < 0.03)
    }

    /// Columns along the bar's middle row drawn in the accent rather than the track.
    private func filledColumns(_ image: CGImage) throws -> Int {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let row = height / 2
        let pixel = { (x: Int) in Array(pixels[(row * width + x) * 4..<(row * width + x) * 4 + 4]) }
        let fill = pixel(width / 10)
        let track = pixel(width - width / 10)
        #expect(fill != track)
        return (0..<width).filter { x in
            let p = pixel(x)
            let toFill = zip(p, fill).map { abs(Int($0) - Int($1)) }.reduce(0, +)
            let toTrack = zip(p, track).map { abs(Int($0) - Int($1)) }.reduce(0, +)
            return toFill < toTrack
        }.count
    }
}
