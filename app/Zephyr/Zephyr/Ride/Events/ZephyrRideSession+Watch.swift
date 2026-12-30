// Ride/Events/ZephyrRideSession+Watch.swift
// Zephyr
//
// Watching the rest of a race after your line: the camera follows the leader, a rival, the next to finish or a rider
// picked from the live results. The engine spins your trainer easy and keeps your recording as it was at the line.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// The camera Zephyr World draws: the rider's eye is yours alone, so watching another rider it's the chase.
    var worldCamera: RideCamera { isWatching && camera == .firstPerson ? .chase : camera }

    /// Starts watching (or follows another target while watching).
    func watchRace(_ target: WatchTarget = .leader) {
        let json: Any = switch target {
        case .leader: "leader"
        case .nextToFinish: "nextToFinish"
        case .rival: "rival"
        case .rider(let id): ["rider": id]
        }
        if !isWatching { setCleanView(false) }
        command(["do": "watch", "target": json])
    }

    /// The rider ahead of (or behind) the one watched, still racing.
    func watchStep(ahead: Bool) {
        command(["do": "watchStep", "ahead": ahead])
    }

    /// Leaves the race (Done, Esc, the last rider in): the ride ends at your line and its summary shows.
    func stopWatching() {
        guard isWatching else { return }
        finish()
    }
}
