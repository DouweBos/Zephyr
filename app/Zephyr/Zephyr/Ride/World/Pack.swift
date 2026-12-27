// Ride/World/Pack.swift
// Zephyr
//
// The riders round you: a small group on the road ahead, each in their own kit, drifting forward and back through
// the bunch at the rider's pace so the road never feels empty.

import Foundation
import RealityKit
import simd
import ZephyrKit

@MainActor
final class Pack {
    struct Rider {
        let avatar: RiderAvatar
        /// Metres ahead of you, before the drift.
        let gap: Double
        /// Metres right of the road's centre line.
        let lane: Double
        let drift: Double
        let phase: Double
        let cadence: Double
        var crank: Float
        var posture: SaddlePosture
        var lean = CorneringLean()
    }

    let root = Entity()
    private(set) var riders: [Rider] = []
    private var time = 0.0

    init(count: Int = 7) {
        let kits = Theme.World.kits, skins = Theme.World.skins, frames = Theme.World.frames
        let gaps: [Double] = [7, 11, 15.5, 19, 24, 30, 37, 45]
        let lanes: [Double] = [3.6, 2.5, 3.9, 2.8, 3.5, 2.3, 3.8, 3.0]
        for k in 0..<min(count, gaps.count) {
            let accents = [Theme.World.helmet, Theme.World.bibs, kits[(k + 3) % kits.count]]
            let kit = RiderAvatar.Kit(jersey: kits[k % kits.count], accent: accents[k % accents.count],
                                      skin: skins[(k * 2 + 1) % skins.count], hair: k % 2 == 0 ? Theme.World.trunk : Theme.World.tyre,
                                      frame: frames[(k * 3 + 1) % frames.count])
            let rider = Rider(avatar: RiderAvatar(kit: kit), gap: gaps[k], lane: lanes[k], drift: 2 + Double(k % 3) * 1.5,
                              phase: Double(k) * 1.7, cadence: 0.94 + Double((k * 7) % 5) * 0.03, crank: Float(k) * 0.9,
                              posture: SaddlePosture(seed: Double(k) * 7.3))
            root.addChild(rider.avatar.root)
            riders.append(rider)
        }
    }

    /// Places the group around `distance` on the route; they pedal at about your cadence.
    func update(route: Route, distance: Double, cadence: Double, speed: Double, dt: Float) {
        time += Double(dt)
        for k in riders.indices {
            let rider = riders[k]
            let at = distance + rider.gap + rider.drift * sin(time * 0.05 + rider.phase)
            let here = route.position(at: at), ahead = route.position(at: at + 2.5)
            let right = SIMD3(Float(sin(here.heading)), 0, Float(cos(here.heading)))
            let lane = right * Float(rider.lane)
            let position = SIMD3(Float(here.x), Float(here.elevationM) + 0.08, Float(-here.y)) + lane
            let target = SIMD3(Float(ahead.x), Float(ahead.elevationM) + 0.08, Float(-ahead.y)) + lane
            rider.avatar.root.look(at: target, from: position, relativeTo: nil)
            riders[k].lean.update(speed: speed, curvature: route.curvature(at: at), dt: Double(dt))
            rider.avatar.lean(riders[k].lean.angle)
            riders[k].crank += Float(cadence * rider.cadence / 60 * 2 * .pi) * dt
            rider.avatar.pedal(crank: riders[k].crank, speed: Float(speed), dt: dt)
            riders[k].posture.update(grade: route.smoothedGrade(at: at, ahead: 30), cadence: cadence, dt: Double(dt))
        }
    }
}
