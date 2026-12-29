// Ride/Events/ZephyrRideSession+Event.swift
// Zephyr
//
// An event ridden in Zephyr Ride: the pen's countdown to the gun, the race position and line points once a second,
// laps for the roll-out and each lap, and the result saved on the activity.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// The line's points stay up this long.
    static let lineBannerSeconds = 8.0
    /// Your finish card stays up this long before the ride rides on.
    static let finishCardSeconds = 20

    var isRace: Bool { event?.kind == .race }
    var isInPen: Bool { (penSeconds ?? 0) > 0 }

    /// Into the pen: the clock counts down to the gun (sped up with the ride in testing), then the ride goes. Joining late
    /// it goes at once. `session` is the planned session a race or group ride stands in for.
    func openPen(seconds: Double, session: PlannedSession?) {
        eventSession = session
        guard seconds > 0 else { return start() }
        penSeconds = seconds
        let speed = Double(timeScale)
        Task { [weak self] in
            while let left = self?.penSeconds, left > 0 {
                try? await Task.sleep(for: .milliseconds(250))
                self?.countDownPen(0.25 * speed)
            }
            self?.penSeconds = nil
            self?.start()
        }
    }

    /// The pen's clock runs only once the world is in, so a short pen never ends before the road and the field are drawn.
    func countDownPen(_ seconds: Double) {
        guard let left = penSeconds, isWorldReady else { return }
        penSeconds = max(0, left - seconds)
    }

    /// Once a second: your race position, a line's points while they're fresh, and laps at the roll-out's end, each lap
    /// and the line.
    func refreshEvent() {
        guard let run = group.run else { return }
        racePosition = group.racePosition()
        // Each line shows once, its points filling in while it's up.
        if let newest = run.lines.last {
            if newest.key != lineShownKey {
                lineShownKey = newest.key
                lineShownAt = group.time
                lineBanner = newest
            } else if lineBanner != nil {
                lineBanner = newest
            }
        }
        if lineBanner != nil, group.time - lineShownAt > Self.lineBannerSeconds { lineBanner = nil }
        let lapM = route.lengthM
        let marks = [run.rollOutM] + (lapM > 0 ? stride(from: run.startM + lapM, to: run.finishM, by: lapM).map { $0 } : []) + [run.finishM]
        let passed = marks.filter { distance >= $0 }.count
        if run.isRace, passed > eventLapsMarked {
            eventLapsMarked = passed
            markLap()
        }
        fence = group.fenceStatus
        catchUp = group.catchUpStatus
        // Left at the fence: a lap closes the event part, and the ride rides on free.
        if eventLeftSec == nil, group.leftEventAt != nil {
            eventLeftSec = recorder.seconds
            fence = nil
            markLap()
            cue(.segmentFinish)
        }
        if eventFinishedSec == nil, run.finishTimes[0] != nil {
            eventFinishedSec = recorder.seconds
            keepFinish()
            if !run.isRace { markLap() }
            cue(.segmentFinish)
        }
    }

    /// Takes the sticky bottle back to a group ride's tail, when it's ready.
    func takeBottle() {
        guard phase == .riding, group.takeBottle() else { return }
        catchUp = group.catchUpStatus
    }

    /// The race's field offered as rivals, with those you've picked.
    var rivalPicks: RivalPicks? { group.rivalPicks() }

    /// Picks a rider as a rival or lets them go, in the pen or during the race.
    func toggleRival(_ id: Int) {
        group.toggleRival(id)
        rivalIDs = group.rivalIDs
        standings = group.standings()
        if phase == .riding { racePosition = group.racePosition() }
    }

    /// The rivals' places along the road, for the minimap.
    var rivalDistances: [Double] { group.riders.filter { rivalIDs.contains($0.id) && $0.isOnRoad }.map(\.distance) }

    /// "You left the event" shows this long after the fence's countdown runs out.
    static let leftCardSeconds = 8

    /// The left-the-event card is up.
    var showsLeftCard: Bool { eventLeftSec.map { recorder.seconds - $0 < Self.leftCardSeconds } ?? false }

    /// Your finish card is up: the first seconds after the line.
    var showsFinishCard: Bool { eventFinishedSec.map { recorder.seconds - $0 < Self.finishCardSeconds } ?? false }

    /// The result saved on the activity: the race's places and points, or a group ride or workout ridden with the field.
    func eventResult() -> EventResult? {
        guard let event else { return nil }
        return group.eventResult(eventID: event.id, fieldSize: group.riders.count)
    }
}
