import Foundation
import simd
import Testing
@testable import Zephyr

/// The tiles Zephyr World is sent as the rider goes, with tile builds stood in for by a fixed delay. In WorldLinkTests'
/// serialized suite, so its tile-building tests don't hold up the updates being timed.
extension WorldLinkTests {
    /// A streamer whose level 0 tiles take `nearDelay` to build and the rest a moment.
    static func slowStreamer(nearDelay: Duration) -> WorldLinkStreamer {
        WorldLinkStreamer(send: { _ in }, build: { key in
            try? await Task.sleep(for: key.level == 0 ? nearDelay : .milliseconds(20))
            return Data()
        })
    }

    /// Rides east from Market Square at `speed` m/s of real time for `seconds`, once the ring round the start is in;
    /// the share of updates with the level 0 tile under the rider already sent.
    static func onBuiltRoad(_ streamer: WorldLinkStreamer, speed: Double, seconds: Double) async -> Double {
        let scene = WorldScene()
        let y = -3600.0
        let clock = ContinuousClock()
        func now(_ since: ContinuousClock.Instant) -> Double {
            let d = clock.now - since
            return Double(d.components.seconds) + Double(d.components.attoseconds) * 1e-18
        }
        streamer.update(scene, x: 0, y: y)
        let warm = clock.now
        while now(warm) < 1.5 {
            streamer.update(scene, x: 0, y: y)
            try? await Task.sleep(for: .milliseconds(16))
        }
        var built = 0, frames = 0
        let start = clock.now
        while now(start) < seconds {
            let x = speed * now(start)
            streamer.update(scene, x: x, y: y)
            frames += 1
            if streamer.sent.contains(TileKey(level: 0, x: Int(floor(x / 256)), y: Int(floor(y / 256)))) { built += 1 }
            try? await Task.sleep(for: .milliseconds(16))
        }
        return Double(built) / Double(frames)
    }

    @Test func aFastRiderArrivesOnBuiltRoad() async {
        // 40 times a 36 km/h ride, with each near tile taking 0.8 s: the ring round the rider alone gives under that.
        let streamer = Self.slowStreamer(nearDelay: .milliseconds(800))
        let share = await Self.onBuiltRoad(streamer, speed: 400, seconds: 4)
        #expect(share > 0.9, "on built road \(share)")
        #expect(simd_length(streamer.velocity - SIMD2(400, 0)) < 40)
    }

    @Test func tilesAheadStayInsideTheNearRing() {
        let wanted = TileKey.wanted(around: 100, -3600, ahead: SIMD2(100 + WorldLinkStreamer.maxLead, -3600))
        let plain = TileKey.wanted(around: 100, -3600)
        #expect(wanted.filter { $0.level == 0 }.count > plain.filter { $0.level == 0 }.count)
        // Each tile ahead takes the place of the level 1 tile over the same ground, never doubling it.
        for key in wanted where key.level == 0 {
            #expect(!wanted.contains(TileKey(level: 1, x: key.x, y: key.y)))
        }
        #expect(TileKey.wanted(around: 100, -3600, ahead: SIMD2(100, -3600)) == plain)
    }

    @Test func aJumpIsNotSpeed() {
        let streamer = Self.slowStreamer(nearDelay: .zero)
        let scene = WorldScene()
        streamer.update(scene, x: 0, y: -3600, time: 0)
        streamer.update(scene, x: 20_000, y: -3600, time: 1 / 60)
        #expect(streamer.velocity == .zero)
    }
}
