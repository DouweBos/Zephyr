// Components/MinimapBackdrop.swift
// Zephyr
//
// The minimap's land and sea: Aeolia, the classic climbs and the imported routes' islands at 100 m a pixel, painted
// once per world by the ride engine off the main actor; the nearby tiles (MinimapTiles) paint finer with the same colours.

import CoreGraphics
import simd
import SwiftUI

@MainActor
enum MinimapBackdrop {
    nonisolated struct Extent: Equatable, Sendable {
        var minX: Double, maxX: Double, minY: Double, maxY: Double
    }

    /// Aeolia and Summit Isle, world metres, until the engine says where its islands are.
    nonisolated static let aeoliaExtent = Extent(minX: -26_000, maxX: 30_000, minY: -17_000, maxY: 33_000)
    nonisolated static let metresPerPixel = 100.0

    private(set) static var image: CGImage?
    /// The islands' shape alone, white land on clear sea with the relief shaded, for the HUD's clean map.
    private(set) static var shape: CGImage?
    /// What the image covers: Aeolia's extent grown to every island moored in the world it was painted for.
    private(set) static var extent: Extent = aeoliaExtent
    private static var paintedFor: UInt64?
    private static var painting = false

    /// Paints it in the background for the world rides use, if it isn't already, for the map's next refresh.
    static func warm() {
        guard !painting else { return }
        painting = true
        let palette = Palette()
        Task.detached(priority: .userInitiated) {
            // Read off the main actor: the world takes seconds to build the first time.
            let world = EngineMinimap.world
            let stale = await MainActor.run { paintedFor != world }
            let painted = stale && world != 0 ? paint(palette) : nil
            await MainActor.run {
                painting = false
                if let painted { store(painted, world: world) }
            }
        }
    }

    /// Paints it now, for previews and snapshots that draw a single frame.
    static func prepare() {
        let world = EngineMinimap.world
        guard paintedFor != world, let painted = paint(Palette()) else { return }
        store(painted, world: world)
    }

    private static func store(_ painted: Painted, world: UInt64) {
        // Another world's tiles may have islands where this one has sea, or the other way round.
        if paintedFor != nil { MinimapTiles.clear() }
        image = painted.image
        shape = painted.shape
        extent = painted.extent
        paintedFor = world
        MinimapPaths.install(painted.features)
        MinimapTiles.revision.bump()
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

        /// In the engine's order: sea, shallow, grass, dry, rock, sand, field, forest, village.
        var numbers: [Double] {
            [sea, shallow, grass, dry, rock, sand, field, forest, village].flatMap { [$0.x, $0.y, $0.z] }
        }
    }

    nonisolated struct Painted: Sendable {
        let image: CGImage?
        let shape: CGImage?
        let extent: Extent
        /// The roads, junctions and towns drawn over it.
        let features: EngineMinimap.Features
    }

    nonisolated static func paint(_ palette: Palette) -> Painted? {
        guard let e = EngineMinimap.extent() else { return nil }
        let width = Int((e.maxX - e.minX) / metresPerPixel), height = Int((e.maxY - e.minY) / metresPerPixel)
        let image = paint(palette, minX: e.minX, maxY: e.maxY, width: width, height: height, metresPerPixel: metresPerPixel, detail: false)
        let shape = paint(palette, minX: e.minX, maxY: e.maxY, width: width, height: height, metresPerPixel: metresPerPixel, detail: false,
                          look: .shape)
        return Painted(image: image, shape: shape, extent: e, features: EngineMinimap.features())
    }

    /// How the ground paints: in its colours; the islands' shape alone (white land, clear sea); or the HUD's clean
    /// tiles, white land with the sea and inland water pale, opaque so they lie over the shape.
    nonisolated enum Look: Sendable { case painted, shape, clean }

    // swiftlint:disable:next function_parameter_count
    /// Land and sea from `minX`, `maxY` (the top-left corner) east and south, as the engine paints it; with `detail`,
    /// woods, polder fields and inland water too, for the nearby tiles.
    nonisolated static func paint(_ palette: Palette, minX: Double, maxY: Double, width: Int, height: Int, metresPerPixel: Double,
                                  detail: Bool, look: Look = .painted) -> CGImage? {
        EngineMinimap.paint(palette, minX: minX, maxY: maxY, width: width, height: height, metresPerPixel: metresPerPixel, detail: detail,
                            look: look)
    }
}
