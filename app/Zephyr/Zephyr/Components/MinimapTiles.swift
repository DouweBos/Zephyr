// Components/MinimapTiles.swift
// Zephyr
//
// The minimap's ground, sharper than the backdrop: kilometre tiles with woods, polder fields and inland water, painted
// off the main actor at the scale the map is drawn at (5 m a pixel for the HUD's Nearby), the last few kept.

import CoreGraphics
import Foundation
import Observation
import ZephyrKit

/// Counts the ground landing (a tile, the backdrop). The maps read it as they draw, so one whose inputs haven't moved
/// (a rider waiting in a race's pen, a ride's summary) still redraws once its ground is painted.
@MainActor
@Observable
final class MinimapGroundRevision {
    private(set) var count = 0
    func bump() { count += 1 }
}

@MainActor
enum MinimapTiles {
    struct Key: Hashable, Sendable {
        let x: Int, y: Int
        var metresPerPixel: Double = MinimapTiles.metresPerPixel
        /// The HUD's clean look rather than the painted ground.
        var clean = false

        var minX: Double { Double(x) * MinimapTiles.sizeM }
        var maxY: Double { Double(y + 1) * MinimapTiles.sizeM }
        var pixels: Int { Int(MinimapTiles.sizeM / metresPerPixel) }
    }

    nonisolated static let sizeM = 1000.0
    nonisolated static let metresPerPixel = 5.0
    /// The scales tiles paint at: the flat view's big card at 2.5 m, its whole route as coarse as 40 m.
    nonisolated static let scales = [2.5, 5, 10, 20, 40]
    /// Kept by pixels, so a big card's fine tiles and a whole route's coarse ones both fit: about 24 MB.
    static let keptPixels = 6_000_000

    static let revision = MinimapGroundRevision()
    /// Tiles painting at once: a ride's first frames want a card's worth together.
    static let parallel = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount / 3))
    private(set) static var images: [Key: CGImage] = [:]
    private static var painting: Set<Key> = []
    private static var used: [Key] = []

    /// The tiles round a point, `ring` deep, nearest first.
    static func around(x: Double, y: Double, ring depth: Int = 1) -> [Key] {
        let cx = Int(floor(x / sizeM)), cy = Int(floor(y / sizeM))
        let ring = (-depth...depth).flatMap { dx in (-depth...depth).map { dy in Key(x: cx + dx, y: cy + dy) } }
        return ring.sorted { abs($0.x - cx) + abs($0.y - cy) < abs($1.x - cx) + abs($1.y - cy) }
    }

    /// The tiles a frame shows, nearest its centre first.
    static func covering(_ frame: MinimapFrame, metresPerPixel: Double) -> [Key] {
        let halfW = frame.size.width / 2 * frame.metresPerPoint, halfH = frame.size.height / 2 * frame.metresPerPoint
        let xs = Int(floor((frame.centerX - halfW) / sizeM))...Int(floor((frame.centerX + halfW) / sizeM))
        let ys = Int(floor((frame.centerY - halfH) / sizeM))...Int(floor((frame.centerY + halfH) / sizeM))
        let cx = frame.centerX / sizeM - 0.5, cy = frame.centerY / sizeM - 0.5
        return xs.flatMap { x in ys.map { Key(x: x, y: $0, metresPerPixel: metresPerPixel) } }
            .sorted { hypot(Double($0.x) - cx, Double($0.y) - cy) < hypot(Double($1.x) - cx, Double($1.y) - cy) }
    }

    /// The coarsest scale at least as sharp as a frame's points, so a big card's ground isn't stretched into a blur.
    static func scale(for frame: MinimapFrame) -> Double {
        scales.last { $0 <= frame.metresPerPoint } ?? scales[0]
    }

    /// The painted tiles round a point; the missing ones start painting, a few at a time, for the next refresh.
    static func tiles(x: Double, y: Double, ring: Int = 1) -> [(Key, CGImage)] {
        tiles(around(x: x, y: y, ring: ring))
    }

    static func tiles(_ wanted: [Key]) -> [(Key, CGImage)] {
        for key in wanted where images[key] == nil && !painting.contains(key) && painting.count < parallel {
            painting.insert(key)
            let palette = MinimapBackdrop.Palette()
            // Asked for by a map on screen: a ride's first frames shouldn't wait behind background work.
            Task.detached(priority: .userInitiated) {
                let image = paint(key, palette)
                await MainActor.run { store(key, image) }
            }
        }
        let wantedSet = Set(wanted)
        used.removeAll { wantedSet.contains($0) }
        used.append(contentsOf: wanted)
        return wanted.compactMap { key in images[key].map { (key, $0) } }
    }

    /// Paints the tiles round a point now, for previews and snapshots that draw a single frame.
    static func prepare(x: Double, y: Double, ring: Int = 1) {
        prepare(around(x: x, y: y, ring: ring))
    }

    static func prepare(_ keys: [Key]) {
        for key in keys where images[key] == nil { store(key, paint(key, MinimapBackdrop.Palette())) }
    }

    /// Forgets every tile, when the world's islands change under them.
    static func clear() {
        images = [:]
        used = []
        revision.bump()
    }

    private static func store(_ key: Key, _ image: CGImage?) {
        painting.remove(key)
        images[key] = image
        used.removeAll { $0 == key }
        used.append(key)
        var total = used.reduce(0) { $0 + (images[$1] == nil ? 0 : $1.pixels * $1.pixels) }
        while total > keptPixels, used.count > 1 {
            let old = used.removeFirst()
            if images.removeValue(forKey: old) != nil { total -= old.pixels * old.pixels }
        }
        revision.bump()
    }

    nonisolated static func paint(_ key: Key, _ palette: MinimapBackdrop.Palette) -> CGImage? {
        MinimapBackdrop.paint(palette, minX: key.minX, maxY: key.maxY, width: key.pixels, height: key.pixels,
                              metresPerPixel: key.metresPerPixel, detail: true, look: key.clean ? .clean : .painted)
    }
}
