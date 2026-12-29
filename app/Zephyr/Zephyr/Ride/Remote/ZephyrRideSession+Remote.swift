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
                                                 note: RideWorkoutCard.note(player.ergStatus), index: current.index,
                                                 guideWatts: player.guideWatts)
            }
        }
        let junction = junctionAhead.map { RideRemoteStatus.Junction(name: $0.name, metres: $0.metres, turn: nextTurn ?? .straight) }
        var status = RideRemoteStatus(title: title, phase: phase, power: displayPower, heartRate: metrics.heartRate.map { Int($0) },
                                      cadence: metrics.cadence.map { Int($0) }, speed: speed * 3.6, distance: ridden,
                                      elapsedSec: recorder.seconds, grade: grade, interval: interval, junction: junction, isErg: isErg,
                                      riders: nearbyStandings, draft: draft, partner: partner)
        status.segment = liveSegment.map {
            .init(name: $0.segment.name, kind: $0.segment.kind, elapsedSec: $0.elapsed, metresToGo: $0.metresToGo, deltaToRecord: ghostDelta($0))
        }
        status.segmentResult = segmentResult.map {
            .init(name: $0.name, kind: $0.kind, seconds: $0.seconds, previousBest: previousBest(on: $0.segmentID, before: $0),
                  rank: $0.rank, fieldSize: $0.fieldSize)
        }
        status.nextSegment = route.segmentAhead(of: distance).map {
            .init(name: $0.segment.segment.name, kind: $0.segment.segment.kind, metres: $0.metres)
        }
        status.laps = lapCount
        status.inWorkout = isRidingWorkout
        status.rideID = id.uuidString
        status.setupKey = RideRemoteSetup.key(route: route, workout: workout, steps: remoteSteps, partners: remotePartners)
        status.position = distance
        status.pack = group.bots.filter(\.isOnRoad).map(\.distance)
        status.workoutSec = player?.position
        status.canChangePartner = canChangePartner
        status.event = event.map {
            var event = RideRemoteStatus.EventStatus(name: $0.name, kind: $0.kind, distanceM: $0.distanceM, penSeconds: penSeconds,
                                                     position: racePosition, line: lineBanner, finish: showsFinishCard ? eventResult() : nil)
            event.fence = fence
            event.leftEvent = showsLeftCard ? true : nil
            event.catchUp = catchUp
            event.rivalPicks = racePosition?.finished == true ? nil : rivalPicks
            event.watching = watchStatus.map(Self.forThePhone)
            return event
        }
        status.rivals = rivalIDs.isEmpty ? nil : rivalDistances
        status.gear = shownGear
        status.trainerDifficulty = Int((feel.difficulty * 100).rounded())
        status.camera = camera
        if let fan, fan.isConnected {
            status.fanMode = fan.settings.mode
            status.fanPercent = fan.device.percent
        }
        return status
    }

    /// The watch for the phone's narrower card: the top ten, you and the rider watched.
    static func forThePhone(_ status: RaceWatchStatus) -> RaceWatchStatus {
        RaceWatchStatus(target: status.target, riderID: status.riderID, riderName: status.riderName, place: status.place,
                        metresToGo: status.metresToGo, finished: status.finished, racing: status.racing,
                        rows: status.rows.filter { $0.place <= 10 || $0.isYou || $0.isWatched })
    }

    /// The road, workout and partners for the phone, sent once and again when its key changes.
    var remoteSetup: RideRemoteSetup {
        RideRemoteSetup(route: route, workout: workout, steps: remoteSteps, partners: remotePartners)
    }

    private var remoteSteps: [WorkoutStep]? { isRidingWorkout ? template?.steps(for: .indoor) : nil }
    private var remotePartners: [PacePartner]? { canChangePartner ? partnersOnOffer : nil }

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
        case .pacePartner(let pace): changePartner(to: pace)
        case .lap, .extendInterval, .freeRide, .startTodaysWorkout, .startWorkout, .shift, .trainerDifficulty, .stickyBottle, .rival,
             .cycleCamera, .camera, .snapPhoto, .fanMode:
            performRideAction(command)
        }
    }

    private func performRideAction(_ command: RideRemoteCommand) {
        switch command {
        case .lap: markLap()
        case .extendInterval: extendInterval()
        case .freeRide: dropWorkout()
        case .shift(let up): shift(up: up)
        case .trainerDifficulty(let percent): setDifficulty(Double(percent) / 100)
        case .stickyBottle: takeBottle()
        case .rival(let id): toggleRival(id)
        case .cycleCamera, .camera, .snapPhoto: performCameraAction(command)
        case .fanMode(let mode): fan?.setMode(mode)
        // Workouts come from the plan and library, which the app holds (`AppSession.performRideRemote`).
        default: break
        }
    }

    private func performCameraAction(_ command: RideRemoteCommand) {
        switch command {
        case .cycleCamera: cycleCamera()
        case .camera(let camera): setCamera(camera)
        case .snapPhoto: snapPhoto()
        default: break
        }
    }
}
