// Ride/World/RideCameraRig+Stills.swift
// Zephyr
//
// Where the gallery's stills are taken from: low and in front at a summit, head-on down a long lens at a sprint or
// finish, side-on for a level or badge, with the landmark behind for the scenery, and the camera showing for the rider's
// own shot. Like the cameras, never under the ground or behind a hill.

import Foundation
import simd
import ZephyrKit

extension RideCameraRig {
    func stillShot(_ kind: RideMoment.Kind, _ s: RideCameraSubject, focus: SIMD3<Float>?, current: RideCameraShot) -> RideCameraShot {
        let up = Self.up, chest = s.position + up * 1.1
        var shot: RideCameraShot
        switch kind {
        case .summit:
            shot = RideCameraShot(from: s.position + s.forward * 7 - s.right * 2 + up * 0.9, look: chest, fieldOfView: 38)
        case .sprint, .finish:
            shot = RideCameraShot(from: s.position + s.forward * 16 - s.right * 0.8 + up * 1.3, look: chest + up * 0.1, fieldOfView: 20)
        case .levelUp, .badge:
            shot = RideCameraShot(from: s.position - s.right * 5.5 + s.forward * 1.2 + up * 1.25, look: chest, fieldOfView: 34)
        case .scenic where focus != nil:
            let focus = focus!
            // From beyond the rider, the landmark behind them, the picture leaning toward it.
            var away = s.position - focus
            away.y = 0
            let back = simd_length(away) > 1 ? simd_normalize(away) : -s.forward
            let side = simd_normalize(simd_cross(up, back))
            shot = RideCameraShot(from: s.position + back * 10 + side * 2.5 + up * 2.4, look: chest + (focus + up * 4 - chest) * 0.3,
                                  fieldOfView: 55)
        case .scenic, .manual:
            return current
        }
        shot.from.y = max(shot.from.y, height(at: shot.from) + 0.6)
        shot.from = lifted(shot.from, toSee: chest)
        return shot
    }
}
