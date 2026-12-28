// Components/MinimapTiles.swift
// Zephyr
//
// The minimap's nearby ground, sharp at Nearby's zoom: kilometre tiles at 5 m a pixel with woods, polder fields and
// inland water, painted off the main actor round the rider as they ride, the last few kept.

import CoreGraphics
import Foundation
import ZephyrKit

@MainActor
enum MinimapTiles {
    struct Key: Hashable, Sendable {
        let x: Int, y: Int

        var minX: Double { Double(x) * MinimapTiles.sizeM }
        var maxY: Double { Double(y + 1) * MinimapTiles.sizeM }
    }

    nonisolated static let sizeM = 1000.0
    nonisolated static let metresPerPixel = 5.0
    /// The HUD's Nearby is 1.5 km across, so the 3 × 3 round the rider cover it; the companion's wider one takes the 5 × 5.
    static let kept = 32

    private(set) static var images: [Key: CGImage] = [:]
    private static var painting: Set<Key> = []
    private static var used: [Key] = []

    /// The tiles round a point, `ring` deep, nearest first.
    static func around(x: Double, y: Double, ring depth: Int = 1) -> [Key] {
        let cx = Int(floor(x / sizeM)), cy = Int(floor(y / sizeM))
        let ring = (-depth...depth).flatMap { dx in (-depth...depth).map { dy in Key(x: cx + dx, y: cy + dy) } }
        return ring.sorted { abs($0.x - cx) + abs($0.y - cy) < abs($1.x - cx) + abs($1.y - cy) }
    }

    /// The painted tiles round a point; the missing ones start painting, two at a time, for the next refresh.
    static func tiles(x: Double, y: Double, ring: Int = 1) -> [(Key, CGImage)] {
        let wanted = around(x: x, y: y, ring: ring)
        for key in wanted where images[key] == nil && !painting.contains(key) && painting.count < 2 {
            painting.insert(key)
            let palette = MinimapBackdrop.Palette()
            Task.detached(priority: .utility) {
                let image = paint(key, palette)
                await MainActor.run { store(key, image) }
            }
        }
        used.removeAll { wanted.contains($0) }
        used.append(contentsOf: wanted)
        return wanted.compactMap { key in images[key].map { (key, $0) } }
    }

    /// Paints the tiles round a point now, for previews and snapshots that draw a single frame.
    static func prepare(x: Double, y: Double, ring: Int = 1) {
        for key in around(x: x, y: y, ring: ring) where images[key] == nil { store(key, paint(key, MinimapBackdrop.Palette())) }
    }

    private static func store(_ key: Key, _ image: CGImage?) {
        painting.remove(key)
        images[key] = image
        used.removeAll { $0 == key }
        used.append(key)
        while used.count > kept { images[used.removeFirst()] = nil }
    }

    nonisolated static func paint(_ key: Key, _ palette: MinimapBackdrop.Palette) -> CGImage? {
        let pixels = Int(sizeM / metresPerPixel)
        return MinimapBackdrop.paint(palette, minX: key.minX, maxY: key.maxY, width: pixels, height: pixels,
                                     metresPerPixel: metresPerPixel, detail: true)
    }
}
