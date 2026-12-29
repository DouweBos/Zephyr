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

    /// Rides east from Market Square at `speed` m/s for `seconds` of virtual time, 60 updates a second, once the ring
    /// round the start is in; the share of updates with the level 0 tile under the rider already sent. Builds finish at
    /// virtual times, so a loaded machine makes the test slower, never the tiles later.
    static func onBuiltRoad(_ streamer: WorldLinkStreamer, builds: VirtualBuilds, speed: Double, seconds: Double) async -> Double {
        let scene = WorldScene()
        let y = -3600.0
        let dt = 1.0 / 60
        var t = 0.0
        func step(x: Double) async {
            builds.advance(to: t)
            await settle(streamer, builds)
            streamer.update(scene, x: x, y: y, time: t)
            await settle(streamer, builds)
        }
        while t < 1.5 {
            await step(x: 0)
            t += dt
        }
        var built = 0, frames = 0
        let start = t
        while t - start < seconds {
            let x = speed * (t - start)
            await step(x: x)
            frames += 1
            if streamer.sent.contains(TileKey(level: 0, x: Int(floor(x / 256)), y: Int(floor(y / 256)))) { built += 1 }
            t += dt
        }
        return Double(built) / Double(frames)
    }

    /// Waits until every build the streamer has going is waiting on virtual time and every finished one is delivered.
    private static func settle(_ streamer: WorldLinkStreamer, _ builds: VirtualBuilds) async {
        let deadline = ContinuousClock.now + .seconds(10)
        var tries = 0
        while streamer.building != builds.pending, ContinuousClock.now < deadline {
            // Yielding lets the deliveries in at once; a short sleep now and then lets the detached builds run.
            tries += 1
            if tries % 50 == 0 { try? await Task.sleep(for: .milliseconds(1)) } else { await Task.yield() }
        }
    }

    @Test func aFastRiderArrivesOnBuiltRoad() async {
        // 40 times a 36 km/h ride, with each near tile taking 0.8 s: the ring round the rider alone gives under that.
        let builds = VirtualBuilds(nearDelay: 0.8)
        let streamer = WorldLinkStreamer(send: { _ in }, build: { await builds.build($0) })
        let share = await Self.onBuiltRoad(streamer, builds: builds, speed: 400, seconds: 4)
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

/// Tile builds that finish at a virtual time the test steps: level 0 after `nearDelay`, the rest after a frame or so.
final class VirtualBuilds: @unchecked Sendable {
    private let lock = NSLock()
    private let nearDelay: Double
    private var now = 0.0
    private var waiting: [TileKey: (due: Double, done: CheckedContinuation<Void, Never>)] = [:]

    init(nearDelay: Double) { self.nearDelay = nearDelay }

    var pending: Set<TileKey> { lock.withLock { Set(waiting.keys) } }

    func build(_ key: TileKey) async -> Data {
        await withCheckedContinuation { done in
            lock.withLock { waiting[key] = (now + (key.level == 0 ? nearDelay : 0.02), done) }
        }
        return Data()
    }

    /// Moves virtual time on and lets the builds due by then finish.
    func advance(to time: Double) {
        let due = lock.withLock {
            now = time
            let due = waiting.filter { $0.value.due <= time }
            due.keys.forEach { waiting[$0] = nil }
            return due.values.map(\.done)
        }
        due.forEach { $0.resume() }
    }
}
