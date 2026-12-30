// Ride/Events/ZephyrRideSession+Event.swift
// Zephyr
//
// An event ridden in Zephyr Ride: the pen's countdown to the gun, rivals and the sticky bottle. The engine runs the
// race, its lines and laps, the fence and the result saved on the activity.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// Your finish card stays up this long before the ride rides on.
    static let finishCardSeconds = 20
    /// "You left the event" shows this long after the fence's countdown runs out.
    static let leftCardSeconds = 8

    var isRace: Bool { event?.kind == .race }
    var isInPen: Bool { (penSeconds ?? 0) > 0 }

    /// Into the pen: the engine counts down to the gun once the world is in (sped up with the ride in testing), then
    /// the ride goes. Joining late it goes at once. `session` is the planned session a race or group ride stands in for.
    func openPen(seconds: Double, session: PlannedSession?) {
        eventSession = session
        var pen: [String: Any] = ["do": "pen", "seconds": max(0, seconds)]
        if let id = session?.id { pen["sessionID"] = id }
        command(pen)
    }

    /// Takes the sticky bottle back to a group ride's tail, when it's ready.
    func takeBottle() {
        guard phase == .riding else { return }
        command(["do": "bottle"])
    }

    /// Picks a rider as a rival or lets them go, in the pen or during the race.
    func toggleRival(_ id: Int) {
        command(["do": "rival", "id": id])
    }

    /// The left-the-event card is up.
    var showsLeftCard: Bool { eventLeftSec.map { seconds - $0 < Self.leftCardSeconds } ?? false }

    /// Your finish card is up: the first seconds after the line.
    var showsFinishCard: Bool { eventFinishedSec.map { seconds - $0 < Self.finishCardSeconds } ?? false }
}
