// Components/MinimapBackdrop.swift
// Zephyr
//
// The minimap's land and sea: Aeolia and the climb islands at 100 m a pixel, shaded by height in the world's paints,
// painted once off the main actor; the nearby tiles (MinimapTiles) paint finer with the same colours.

import CoreGraphics
import simd
import SwiftUI
import ZephyrKit

@MainActor
enum MinimapBackdrop {
    /// Aeolia and the classic climbs' islands off its coast, world metres.
    nonisolated static let extent = (minX: -16_000.0, maxX: 30_000.0, minY: -17_000.0, maxY: 33_000.0)
    nonisolated static let metresPerPixel = 100.0

    private(set) static var image: CGImage?
    private static var painting = false

    /// Paints it in the background, for the map to pick up on its next refresh.
    static func warm() {
        guard image == nil, !painting else { return }
        painting = true
        let palette = Palette()
        Task.detached(priority: .utility) {
            let painted = paint(palette)
            await MainActor.run {
                image = painted
                painting = false
                MinimapTiles.revision.bump()
            }
        }
    }

    /// Paints it now, for previews and snapshots that draw a single frame.
    static func prepare() {
        guard image == nil else { return }
        image = paint(Palette())
        MinimapTiles.revision.bump()
    }

    nonisolated struct Palette: Sendable {
        let sea, shallow, grass, dry, rock, sand, field, forest: SIMD3<Double>

        @MainActor init() {
            sea = Self.rgb(Theme.World.paint(.water))
            shallow = Self.rgb(Theme.World.paint(.waterShallow))
            grass = Self.rgb(Theme.World.paint(.grass))
            dry = Self.rgb(Theme.World.paint(.grassDry))
            rock = Self.rgb(Theme.World.paint(.rock))
            sand = Self.rgb(Theme.World.paint(.sand))
            field = Self.rgb(Theme.World.paint(.field))
            forest = Self.rgb(Theme.World.paint(.foliage))
        }

        @MainActor static func rgb(_ color: Color) -> SIMD3<Double> {
            let c = color.resolve(in: EnvironmentValues())
            return SIMD3(Double(c.red), Double(c.green), Double(c.blue))
        }
    }

    nonisolated static func paint(_ palette: Palette) -> CGImage? {
        let width = Int((extent.maxX - extent.minX) / metresPerPixel), height = Int((extent.maxY - extent.minY) / metresPerPixel)
        return paint(palette, minX: extent.minX, maxY: extent.maxY, width: width, height: height, metresPerPixel: metresPerPixel,
                     detail: false)
    }

    // swiftlint:disable function_parameter_count
    /// Land and sea from `minX`, `maxY` (the top-left corner) east and south; with `detail`, woods, polder fields and
    /// inland water too, for the nearby tiles.
    nonisolated static func paint(_ palette: Palette, minX: Double, maxY: Double, width: Int, height: Int, metresPerPixel: Double,
                                  detail: Bool) -> CGImage? {
        // swiftlint:enable function_parameter_count
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let map = WorldMap.aeolia
        for row in 0..<height {
            for column in 0..<width {
                let x = minX + (Double(column) + 0.5) * metresPerPixel, y = maxY - (Double(row) + 0.5) * metresPerPixel
                let h = map.terrain(x: x, y: y)
                var c: SIMD3<Double>
                if h < IslandTerrain.seaLevel {
                    c = simd_mix(palette.shallow, palette.sea, SIMD3(repeating: min(1, (IslandTerrain.seaLevel - h) / 20)))
                } else if detail, IslandTerrain.waterLevel(x: x, y: y) != nil {
                    c = palette.shallow
                } else {
                    // Shaded over at least 20 m, so fine tiles show the land's shape rather than its noise.
                    let reach = max(metresPerPixel, 20), east = map.terrain(x: x + reach, y: y)
                    c = simd_mix(palette.grass, palette.dry, SIMD3(repeating: min(1, h / 600) * 0.6))
                    if detail {
                        c = simd_mix(c, palette.field, SIMD3(repeating: IslandTerrain.polder(x: x, y: y) * 0.5))
                        let woods = map.island(x: x, y: y).map { $0.cover(x: x, y: y) == .forest ? 1.0 : 0.0 }
                            ?? IslandTerrain.forest(x: x, y: y, elevationM: h)
                        c = simd_mix(c, palette.forest, SIMD3(repeating: woods * 0.75))
                    }
                    c = simd_mix(c, palette.rock, SIMD3(repeating: min(1, max(0, (h - 900) / 700))))
                    c = simd_mix(c, palette.sand, SIMD3(repeating: max(0, 1 - (h - IslandTerrain.seaLevel) / 3)))
                    // Lit from the west, so ridges read.
                    c *= 0.85 + max(-0.25, min(0.25, (h - east) / reach * 2))
                }
                let k = (row * width + column) * 4
                pixels[k] = UInt8(max(0, min(255, c.x * 255)))
                pixels[k + 1] = UInt8(max(0, min(255, c.y * 255)))
                pixels[k + 2] = UInt8(max(0, min(255, c.z * 255)))
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        return context.makeImage()
    }
}
