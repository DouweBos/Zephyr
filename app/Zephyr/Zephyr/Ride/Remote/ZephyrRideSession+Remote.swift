// Ride/Remote/ZephyrRideSession+Remote.swift
// Zephyr
//
// What the iPhone remote sees of a ride, and what its buttons do to it.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    var remoteStatus: RideRemoteStatus {
        let phase: RideRemoteStatus.Phase = switch self.phase {
        case .ready: .ready
        case .riding: isPaused ? .paused : .riding
        case .finished: .finished
        }
        let interval = player.flatMap { player in
            player.current.map { current in
                let asked = player.askedWatts ?? 0
                let average = tracker.averageWatts(in: current.index).flatMap { asked > 0 ? Int(($0 / asked * 100).rounded()) : nil }
                return RideRemoteStatus.Interval(label: current.label, targetWatts: player.targetWatts,
                                                 secondsLeft: player.timeLeftInInterval, next: player.next?.label,
                                                 zone: PowerZones.zone(forFraction: asked / ftp).index, averagePercent: average,
                                                 note: RideWorkoutCard.note(player.ergStatus))
            }
        }
        let junction = junctionAhead.map { RideRemoteStatus.Junction(name: $0.name, metres: $0.metres, turn: nextTurn ?? .straight) }
        return RideRemoteStatus(title: title, phase: phase, power: displayPower, heartRate: metrics.heartRate.map { Int($0) },
                                cadence: metrics.cadence.map { Int($0) }, speed: speed * 3.6, distance: ridden,
                                elapsedSec: recorder.seconds, grade: grade, interval: interval, junction: junction, isErg: isErg,
                                riders: nearbyStandings, draft: draft, partner: partner)
    }

    /// Two riders either side of you, for the phone's narrower list.
    var nearbyStandings: [GroupStanding] {
        guard let you = standings.firstIndex(where: \.isYou) else { return standings }
        let from = max(0, min(you - 2, standings.count - 5))
        return Array(standings[from..<min(standings.count, from + 5)])
    }

    func perform(_ command: RideRemoteCommand) {
        switch command {
        case .start: start()
        case .togglePause: togglePause()
        case .harder: adjustIntensity(up: true)
        case .easier: adjustIntensity(up: false)
        case .skipInterval: skipInterval()
        case .toggleErg: toggleErg()
        case .finish: finish()
        case .turn(let turn): setTurn(turn)
        }
    }
}
