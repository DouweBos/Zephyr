// Ride/World/WorldLinkStreamer.swift
// Zephyr
//
// Feeds the ride engine what the app still poses itself as the ride goes: the riders once it says how it dresses
// them, an event's course, the atmosphere when it changes, the names over the riders, and a frame per update. The
// world round them the engine builds from the design itself.

import Foundation
import simd
import ZephyrKit

@MainActor
final class WorldLinkStreamer {
    private let send: (Data) -> Void
    /// Whether the engine dresses the riders itself, once it has said; the riders wait for it.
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

    init(send: @escaping (Data) -> Void) {
        self.send = send
    }

    /// The engine's word on the riders: with its own bodies and bikes it needs only their paint.
    func dresses(_ itself: Bool) {
        dressing = itself
    }

    /// Sends the riders again on the next update: the scene changed under it (the Garage re-dressing its rider).
    func redress() {
        ridersSent = nil
    }

    func update(_ scene: WorldScene) {
        if let course = scene.course, course != courseSent {
            courseSent = course
            send(WorldLink.course(course))
        }
        // Again whenever the pack re-dresses a rider (a pace partner in their kit), which the engine swaps in place.
        if ridersSent != scene.pack.revision, let dressing {
            ridersSent = scene.pack.revision
            for (k, rider) in scene.riders.enumerated() {
                if let look = rider.look { send(WorldLink.look(k, look)) }
                send(WorldLink.rider(k, rider, meshes: !dressing))
            }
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
}
