import Foundation
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// Aeolia's own crossings as the app builds them: stone bridges over its water, a gallery near the col.
struct AeoliaBridgeTests {
    private let map = WorldMap.aeolia

    private func instances(near p: (x: Double, y: Double)) -> [SceneryInstance] {
        let key = TileKey(level: 0, x: Int(floor(p.x / 256)), y: Int(floor(p.y / 256)))
        return Scenery.scatter(key, map: map).instances.filter {
            hypot(Double($0.transform.columns.3.x) - p.x, -Double($0.transform.columns.3.z) - p.y) < 30
        }
    }

    @Test func everyCrossingHasABridge() {
        var crossings = 0, built = 0
        for road in map.roads where map.decks[road.id] == nil {
            for span in road.bridges {
                crossings += 1
                let p = Scenery.point(on: road, at: (span.lowerBound + span.upperBound) / 2)
                let near = instances(near: (p.x, p.y))
                // A deck under the road and a parapet each side.
                if near.filter({ $0.kind == .deck && $0.variant == 1 }).count >= 3 { built += 1 }
            }
        }
        #expect(crossings > 10)
        #expect(built == crossings, "\(built) of \(crossings) crossings bridged")
    }

    @Test func aGalleryRoofsTheColRoad() throws {
        let gallery = try #require(Scenery.galleryStretch(map: map))
        #expect(gallery.end - gallery.start >= 80)
        let p = Scenery.point(on: gallery.road, at: (gallery.start + gallery.end) / 2)
        #expect(p.elevation > 560)
        let near = instances(near: (p.x, p.y))
        #expect(near.contains { $0.kind == .pier && $0.variant == 0 }, "pillars along the drop")
        #expect(near.filter { $0.kind == .deck && $0.variant == 0 }.count >= 4, "roof and wall")
        #expect(!near.contains { $0.kind == .snowPole || $0.kind == .parapet }, "nothing of the open road inside it")
    }
}
