// Ride/World/WorldLinkStreamer.swift
// Zephyr
//
// Feeds Zephyr World as the ride goes: the models when it connects, the riders once it says how it dresses them, the
// tiles round the rider as they come into range and along the way they're going (built off the main actor), removals for
// those left behind, and a frame per update.

import Foundation
import simd
import ZephyrKit

@MainActor
final class WorldLinkStreamer {
    private let send: (Data) -> Void
    private let build: @Sendable (TileKey) async -> Data
    /// Tiles the renderer has.
    private(set) var sent: Set<TileKey> = []
    private var wanted: Set<TileKey> = []
    /// Where the rider was at the last update and how fast they're going over the ground, for the tiles ahead.
    private var last: (at: SIMD2<Double>, time: TimeInterval)?
    private(set) var velocity = SIMD2<Double>.zero
    private(set) var building: Set<TileKey> = []
    private var introduced = false
    /// Whether the renderer dresses the riders itself, once it has said; the riders wait for it.
    private var dressing: Bool?
    /// The pack's dressing last sent (`Pack.revision`); nil until the riders have gone.
    private var ridersSent: Int?
    /// When the names over the riders last went, and whether they showed: they go once a second, or at once on a toggle.
    private var tagsSent = Date.distantPast
    private var tagsShown: Bool?
    private var courseSent: EventCourse?
    /// The atmosphere last sent and when: sent when it changes, at most four times a second.
    private var atmosphereSent: Atmosphere?
    private var atmosphereAt = Date.distantPast
    /// The tiles wanted round the rider at the last update, for the loading progress.
    private(set) var wantedCount = 0

    /// Tiles build in parallel on all but two of the cores: at the start of a ride the whole ring round the rider is due.
    static let maxBuilds = max(3, ProcessInfo.processInfo.activeProcessorCount - 2)
    /// Level 0 tiles may build beyond `maxBuilds`, this many at a time, so the far rings never hold up the road.
    static let nearBuilds = 4
    /// Seconds of travel built ahead, up to `maxLead` metres (inside level 1's ring): sped up or on a fast descent the
    /// ring round the rider alone gives under a second to build a tile.
    static let lead = 2.5
    static let maxLead = 900.0

    init(send: @escaping (Data) -> Void,
         build: @escaping @Sendable (TileKey) async -> Data = { WorldLink.tile(TerrainTiles.build($0)) }) {
        self.send = send
        self.build = build
    }

    /// Starts over, for a renderer that has just (re)connected.
    func reset() {
        sent = []
        last = nil
        velocity = .zero
        introduced = false
        atmosphereSent = nil
        dressing = nil
        ridersSent = nil
        tagsShown = nil
        courseSent = nil
    }

    /// The renderer's word on the riders: with its own bodies and bikes it needs only their paint.
    func dresses(_ itself: Bool) {
        dressing = itself
    }

    /// Sends the riders again on the next update: the scene changed under it (the Garage re-dressing its rider).
    func redress() {
        ridersSent = nil
    }

    func update(_ scene: WorldScene, x: Double, y: Double, time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if !introduced {
            introduced = true
            send(WorldLink.hello())
            WorldLink.models.forEach(send)
            send(WorldLink.landCover())
        }
        if let course = scene.course, course != courseSent {
            courseSent = course
            send(WorldLink.course(course))
        }
        // Again whenever the pack re-dresses a rider (a pace partner in their kit), which the renderer swaps in place.
        if ridersSent != scene.pack.revision, let dressing {
            ridersSent = scene.pack.revision
            for (k, rider) in scene.riders.enumerated() {
                if let look = rider.look { send(WorldLink.look(k, look)) }
                send(WorldLink.rider(k, rider, meshes: !dressing))
            }
        }
        stream(x, y, time: time)
        let atmosphere = scene.atmosphere
        if atmosphere != atmosphereSent, Date.now.timeIntervalSince(atmosphereAt) >= 0.25 {
            atmosphereSent = atmosphere
            atmosphereAt = .now
            send(WorldLink.atmosphere(atmosphere))
        }
        send(WorldLink.frame(scene.linkFrame))
        if ridersSent != nil, tagsShown != scene.showsNameTags || Date.now.timeIntervalSince(tagsSent) >= 1 {
            tagsSent = .now
            tagsShown = scene.showsNameTags
            send(WorldLink.tags(scene.linkTags, shown: scene.showsNameTags))
        }
    }

    /// Builds the tiles wanted round the rider and along their way that aren't in yet, and drops those left behind.
    private func stream(_ x: Double, _ y: Double, time: TimeInterval) {
        track(x, y, time: time)
        var reach = velocity * Self.lead
        if simd_length(reach) > Self.maxLead { reach *= Self.maxLead / simd_length(reach) }
        wanted = TileKey.wanted(around: x, y, ahead: SIMD2(x, y) + reach)
        wantedCount = wanted.count
        // Nearest first along the way: a tile ahead counts from where the rider will be.
        let soon = SIMD2(x, y) + reach * 0.5
        let missing = wanted.subtracting(sent).subtracting(building)
            .sorted { ($0.level, simd_distance($0.center, soon)) < ($1.level, simd_distance($1.center, soon)) }
        var near = building.filter { $0.level == 0 }.count
        for key in missing {
            let free = key.level == 0 ? near < Self.nearBuilds || building.count < Self.maxBuilds : building.count < Self.maxBuilds
            guard free else { break }
            building.insert(key)
            if key.level == 0 { near += 1 }
            let build = build
            Task.detached(priority: key.level == 0 ? .userInitiated : key.level == 1 ? .medium : .utility) {
                let message = await build(key)
                await MainActor.run { [weak self] in self?.deliver(key, message) }
            }
        }
        // Old tiles stay until whatever replaces their ground is in, so the ground never opens up.
        for key in sent where TileKey.canDrop(key, wanted: wanted, delivered: sent) {
            sent.remove(key)
            send(WorldLink.tileRemove(key))
        }
    }

    /// The rider's speed over the ground, smoothed over half a second; a jump (a new lap, a restart) isn't speed.
    private func track(_ x: Double, _ y: Double, time: TimeInterval) {
        let here = SIMD2(x, y)
        defer { last = (here, time) }
        guard let last, time > last.time else { return }
        let dt = time - last.time
        guard dt < 1, simd_distance(here, last.at) < 500 else {
            velocity = .zero
            return
        }
        velocity += ((here - last.at) / dt - velocity) * min(1, dt / 0.5)
    }

    private func deliver(_ key: TileKey, _ message: Data) {
        building.remove(key)
        // Passed while it built, the renderer would only build it to drop it.
        guard introduced, wanted.contains(key) else { return }
        sent.insert(key)
        send(message)
    }
}
