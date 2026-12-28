// Ride/World/Pack.swift
// Zephyr
//
// The riders round you, drawn where the group ride puts them: each in their own kit, at their own place on the road,
// pedalling at their own cadence, leaning into bends and out of the saddle as their own effort takes them.

import Foundation
import RealityKit
import simd
import ZephyrKit

@MainActor
final class Pack {
    struct Rider {
        let avatar: RiderAvatar
        var crank: Float
        var posture: SaddlePosture
        var lean = CorneringLean()
    }

    let root = Entity()
    private(set) var riders: [Rider] = []
    /// A group standing round the view for stills, which have no ride to move them.
    private var still: (anchor: Double, group: GroupRide)?
    /// Avatars re-dressed as a pace partner, by index, and a count bumped at each re-dress so Zephyr World is sent it.
    private var partnerKits: [Int: PacePartner.Pace] = [:]
    private(set) var revision = 0

    /// One avatar for each bot a ride can carry; those not on the road are hidden.
    init(count: Int = GroupRide.maxBots) {
        let kits = Theme.World.kits, skins = Theme.World.skins, frames = Theme.World.frames
        for k in 0..<count {
            let accents = [Theme.World.helmet, Theme.World.bibs, kits[(k + 3) % kits.count]]
            let kit = RiderAvatar.Kit(jersey: kits[k % kits.count], accent: accents[k % accents.count],
                                      skin: skins[(k * 2 + 1) % skins.count], hair: k % 2 == 0 ? Theme.World.trunk : Theme.World.tyre,
                                      frame: frames[(k * 3 + 1) % frames.count],
                                      build: RiderAvatar.Build.allCases[(k + 1) % RiderAvatar.Build.allCases.count], index: k + 1)
            let rider = Rider(avatar: RiderAvatar(kit: kit), crank: Float(k) * 0.9, posture: SaddlePosture(seed: Double(k) * 7.3))
            root.addChild(rider.avatar.root)
            riders.append(rider)
        }
    }

    /// The group for a still at `distance`: the riders at their starting places, mostly on the road ahead where the
    /// camera sees them.
    func stillGroup(route: Route, distance: Double) -> GroupRide {
        if let still, abs(still.anchor - distance) < 1 { return still.group }
        let group = GroupRide(yourKg: 72, yourFTP: 250, at: distance + 12, isLoop: route.isLoop)
        still = (distance, group)
        return group
    }

    /// Places each bot where the group ride has them; riders not on the road (yet to join, or gone) are hidden, and sunk
    /// well under the ground for Zephyr World, which draws every rider it's sent.
    func update(route: Route, group: GroupRide, dt: Float) {
        dressPartner(group.pacePartner)
        let bots = Array(group.bots)
        for k in riders.indices {
            let rider = riders[k]
            guard k < bots.count, bots[k].isOnRoad else {
                rider.avatar.root.isEnabled = false
                rider.avatar.root.position = Self.hidden
                continue
            }
            let bot = bots[k]
            rider.avatar.root.isEnabled = true
            let here = route.position(at: bot.distance), ahead = route.position(at: bot.distance + 2.5)
            let right = SIMD3(Float(sin(here.heading)), 0, Float(cos(here.heading)))
            let aheadRight = SIMD3(Float(sin(ahead.heading)), 0, Float(cos(ahead.heading)))
            let lane = Float(bot.lane - route.laneShift(at: bot.distance))
            let position = SIMD3(Float(here.x), Float(here.elevationM) + 0.08, Float(-here.y)) + right * lane
            let target = SIMD3(Float(ahead.x), Float(ahead.elevationM) + 0.08, Float(-ahead.y)) + aheadRight * lane
            rider.avatar.root.look(at: target, from: position, relativeTo: nil)
            riders[k].lean.update(speed: bot.speed, curvature: route.curvature(at: bot.distance), dt: Double(dt))
            rider.avatar.lean(riders[k].lean.angle)
            riders[k].crank += Float(bot.cadence / 60 * 2 * .pi) * dt
            rider.avatar.pedal(crank: riders[k].crank, speed: Float(bot.speed), dt: dt,
                               standing: Float(riders[k].posture.standing), sprint: Float(riders[k].posture.sprint))
            riders[k].posture.update(grade: route.smoothedGrade(at: bot.distance, ahead: 30), cadence: bot.cadence,
                                     power: bot.power, ftp: bot.ftp, dt: Double(dt))
        }
    }

    static let hidden = SIMD3<Float>(0, -2000, 0)

    /// The pace partner rides in their pace's kit on a white bike (`RiderLook.pacePartner`), re-dressed when they change.
    private func dressPartner(_ partner: GroupRider?) {
        guard let partner, let pace = partner.partnerPace, partner.id >= 1, partner.id <= riders.count,
              partnerKits[partner.id - 1] != pace else { return }
        let k = partner.id - 1
        let old = riders[k]
        old.avatar.root.removeFromParent()
        let avatar = RiderAvatar(kit: RiderAvatar.Kit(look: .pacePartner(pace)))
        root.addChild(avatar.root)
        riders[k] = Rider(avatar: avatar, crank: old.crank, posture: old.posture, lean: old.lean)
        partnerKits = [k: pace]
        revision += 1
    }

    /// Within these metres of the camera a rider fades out, as in Zephyr World (rider_fade.gdshaderinc), measured to the
    /// middle of their body, so one passing between the chase camera and you never fills the screen.
    static let fadeRange: ClosedRange<Float> = 1.5...2.5

    static func opacity(atCameraDistance distance: Float) -> Float {
        let t = min(max((distance - fadeRange.lowerBound) / (fadeRange.upperBound - fadeRange.lowerBound), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Fades each rider by how close they are to the camera at `eye`.
    func fade(from eye: SIMD3<Float>) {
        for rider in riders {
            let body = rider.avatar.root.position(relativeTo: nil) + SIMD3(0, 0.9, 0)
            let distance = simd_distance(body, eye)
            rider.avatar.detail(near: distance < RiderAvatar.farDistance)
            let opacity = Self.opacity(atCameraDistance: distance)
            // Whole riders carry no opacity, which would draw them as transparent.
            if opacity >= 1 {
                rider.avatar.root.components.remove(OpacityComponent.self)
            } else if rider.avatar.root.components[OpacityComponent.self]?.opacity != opacity {
                rider.avatar.root.components.set(OpacityComponent(opacity: opacity))
            }
        }
    }
}
