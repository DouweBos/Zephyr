// Ride/World/WorldLinkStreamer.swift
// Zephyr
//
// Feeds Zephyr World as the ride goes: the models when it connects, the riders once it says how it dresses them, the
// tiles round the rider as they come into range (built off the main actor), removals for those left behind, and a
// frame per update.

import Foundation
import ZephyrKit

@MainActor
final class WorldLinkStreamer {
    private let send: (Data) -> Void
    private var sent: Set<TileKey> = []
    private var building: Set<TileKey> = []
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

    init(send: @escaping (Data) -> Void) {
        self.send = send
    }

    /// Starts over, for a renderer that has just (re)connected.
    func reset() {
        sent = []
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

    func update(_ scene: WorldScene, x: Double, y: Double) {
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
        let wanted = TileKey.wanted(around: x, y)
        wantedCount = wanted.count
        let missing = wanted.subtracting(sent).subtracting(building)
            .sorted { ($0.level, hypot($0.center.x - x, $0.center.y - y)) < ($1.level, hypot($1.center.x - x, $1.center.y - y)) }
        for key in missing.prefix(max(0, Self.maxBuilds - building.count)) {
            building.insert(key)
            Task.detached(priority: key.level == 0 ? .userInitiated : .utility) {
                let message = WorldLink.tile(TerrainTiles.build(key))
                await MainActor.run { [weak self] in self?.deliver(key, message) }
            }
        }
        // Old tiles stay until whatever replaces their ground is in, so the ground never opens up.
        for key in sent where TileKey.canDrop(key, wanted: wanted, delivered: sent) {
            sent.remove(key)
            send(WorldLink.tileRemove(key))
        }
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

    private func deliver(_ key: TileKey, _ message: Data) {
        building.remove(key)
        guard introduced else { return }
        sent.insert(key)
        send(message)
    }
}
