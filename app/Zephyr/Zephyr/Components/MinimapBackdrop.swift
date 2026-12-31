// Components/MinimapBackdrop.swift
// Zephyr
//
// The minimap's land and sea: Aeolia, the classic climbs and the imported routes' islands at 100 m a pixel, painted
// once per world off the main actor; the nearby tiles (MinimapTiles) paint finer with the same colours. Climb islands
// are coloured by their own land cover, Aeolia by its biomes.

import CoreGraphics
import simd
import SwiftUI
import ZephyrKit

@MainActor
enum MinimapBackdrop {
    nonisolated struct Extent: Equatable, Sendable {
        var minX: Double, maxX: Double, minY: Double, maxY: Double
    }

    /// Aeolia and the classic climbs' islands off its coast, world metres.
    nonisolated static let aeoliaExtent = Extent(minX: -26_000, maxX: 30_000, minY: -17_000, maxY: 33_000)
    nonisolated static let metresPerPixel = 100.0
    /// Sea painted round each island beyond its survey.
    nonisolated static let seaMarginM = 2000.0

    private(set) static var image: CGImage?
    /// The islands' shape alone, white land on clear sea with the relief shaded, for the HUD's clean map.
    private(set) static var shape: CGImage?
    /// What the image covers: Aeolia's extent grown to every island moored in the world it was painted for.
    private(set) static var extent: Extent = aeoliaExtent
    private static var paintedFor: WorldMap?
    private static var painting = false

    /// Paints it in the background for the world rides use, if it isn't already, for the map's next refresh.
    static func warm() {
        guard !painting else { return }
        painting = true
        let palette = Palette()
        Task.detached(priority: .userInitiated) {
            // Read off the main actor: the world takes seconds to build after an import.
            let world = WorldMap.aeolia
            let stale = await MainActor.run { paintedFor !== world }
            let painted = stale ? paint(palette, world: world) : nil
            await MainActor.run {
                painting = false
                if let painted { store(painted, world: world) }
            }
        }
    }

    /// Paints it now, for previews and snapshots that draw a single frame.
    static func prepare() {
        let world = WorldMap.aeolia
        guard paintedFor !== world else { return }
        store(paint(Palette(), world: world), world: world)
    }

    private static func store(_ painted: Painted, world: WorldMap) {
        // Another world's tiles may have islands where this one has sea, or the other way round.
        if paintedFor != nil { MinimapTiles.clear() }
        image = painted.image
        shape = painted.shape
        extent = painted.extent
        paintedFor = world
        MinimapTiles.revision.bump()
    }

    /// Aeolia's extent grown to cover every island in `world`, with sea round them.
    nonisolated static func extent(of world: WorldMap) -> Extent {
        var e = aeoliaExtent
        for island in world.islands {
            e.minX = min(e.minX, island.minX - seaMarginM)
            e.maxX = max(e.maxX, island.maxX + seaMarginM)
            e.minY = min(e.minY, island.minY - seaMarginM)
            e.maxY = max(e.maxY, island.maxY + seaMarginM)
        }
        return e
    }

    nonisolated struct Palette: Sendable {
        let sea, shallow, grass, dry, rock, sand, field, forest, village: SIMD3<Double>

        @MainActor init() {
            sea = Self.rgb(Theme.World.paint(.water))
            shallow = Self.rgb(Theme.World.paint(.waterShallow))
            grass = Self.rgb(Theme.World.paint(.grass))
            dry = Self.rgb(Theme.World.paint(.grassDry))
            rock = Self.rgb(Theme.World.paint(.rock))
            sand = Self.rgb(Theme.World.paint(.sand))
            field = Self.rgb(Theme.World.paint(.field))
            forest = Self.rgb(Theme.World.paint(.foliage))
            village = Self.rgb(Theme.World.roof)
        }

        @MainActor static func rgb(_ color: Color) -> SIMD3<Double> {
            let c = color.resolve(in: EnvironmentValues())
            return SIMD3(Double(c.red), Double(c.green), Double(c.blue))
        }
    }

    nonisolated struct Painted: Sendable {
        let image: CGImage?
        let shape: CGImage?
        let extent: Extent
    }

    nonisolated static func paint(_ palette: Palette, world: WorldMap) -> Painted {
        let e = extent(of: world)
        let width = Int((e.maxX - e.minX) / metresPerPixel), height = Int((e.maxY - e.minY) / metresPerPixel)
        let image = paint(palette, world: world, minX: e.minX, maxY: e.maxY, width: width, height: height,
                          metresPerPixel: metresPerPixel, detail: false)
        let shape = paint(palette, world: world, minX: e.minX, maxY: e.maxY, width: width, height: height,
                          metresPerPixel: metresPerPixel, detail: false, look: .shape)
        return Painted(image: image, shape: shape, extent: e)
    }

    /// How the ground paints: in its colours; the islands' shape alone (white land, clear sea); or the HUD's clean
    /// tiles, white land with the sea and inland water pale, opaque so they lie over the shape.
    nonisolated enum Look: Sendable { case painted, shape, clean }

    // swiftlint:disable function_parameter_count
    /// Land and sea from `minX`, `maxY` (the top-left corner) east and south; with `detail`, woods, polder fields and
    /// inland water too, for the nearby tiles. The ground is worked out on posts no closer than 10 m and blended
    /// between them: the land and its cover change no faster, and a 2.5 m tile paints in a fraction of the time.
    nonisolated static func paint(_ palette: Palette, world map: WorldMap = .aeolia, minX: Double, maxY: Double, width: Int,
                                  height: Int, metresPerPixel: Double, detail: Bool, look: Look = .painted) -> CGImage? {
        // swiftlint:enable function_parameter_count
        let step = detail ? max(metresPerPixel, 10) : metresPerPixel
        let posts = MinimapGround(map: map, palette: palette, detail: detail, minX: minX - step, maxY: maxY + step, step: step,
                                  columns: Int(Double(width) * metresPerPixel / step) + 4,
                                  rows: Int(Double(height) * metresPerPixel / step) + 4)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        // Shaded over at least 20 m, so fine tiles show the land's shape rather than its noise.
        let reach = max(metresPerPixel, 20)
        for row in 0..<height {
            for column in 0..<width {
                let x = minX + (Double(column) + 0.5) * metresPerPixel, y = maxY - (Double(row) + 0.5) * metresPerPixel
                let here = posts.sample(x: x, y: y)
                var c: SIMD3<Double>
                let k = (row * width + column) * 4
                if look != .painted {
                    // Premultiplied: land white with its relief barely shaded; the sea clear for the shape, pale for clean.
                    let east = posts.sample(x: x + reach, y: y).relief
                    let wet = here.height < IslandTerrain.seaLevel || (look == .clean && here.water > 0.5)
                    let lit = 0.94 + max(-0.06, min(0.06, (here.relief - east) / reach))
                    let pale = simd_mix(SIMD3<Double>(repeating: 1), palette.sea, SIMD3(repeating: 0.3))
                    let colour = wet ? (look == .clean ? pale : .zero) : SIMD3(repeating: lit)
                    pixels[k] = UInt8(max(0, min(255, colour.x * 255)))
                    pixels[k + 1] = UInt8(max(0, min(255, colour.y * 255)))
                    pixels[k + 2] = UInt8(max(0, min(255, colour.z * 255)))
                    pixels[k + 3] = wet && look == .shape ? 0 : 255
                    continue
                }
                if here.height < IslandTerrain.seaLevel {
                    c = simd_mix(palette.shallow, palette.sea, SIMD3(repeating: min(1, (IslandTerrain.seaLevel - here.height) / 20)))
                } else {
                    c = simd_mix(here.colour, palette.sand, SIMD3(repeating: max(0, 1 - (here.height - IslandTerrain.seaLevel) / 3)))
                    // Lit from the west, so ridges read.
                    let east = posts.sample(x: x + reach, y: y).relief
                    c *= 0.85 + max(-0.25, min(0.25, (here.relief - east) / reach * 2))
                    // Rivers and lakes, their banks eased rather than stepped.
                    c = simd_mix(c, palette.shallow, SIMD3(repeating: smoothstep(0.35, 0.65, here.water)))
                }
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
