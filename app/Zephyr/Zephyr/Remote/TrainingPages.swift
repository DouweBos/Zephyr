// Remote/TrainingPages.swift
// Zephyr
//
// The Edge's training pages: control the indoor ride, or swap today's ride for strength.

#if os(macOS)
import Foundation
import ZephyrKit

/// Skip, pause ERG and ±5% for the ride in progress; Start when there's none.
@MainActor
final class WorkoutPage: RemotePage {
    let title = "Workout"
    let columns = 2
    private weak var app: AppSession?

    init(app: AppSession) { self.app = app }

    private var ride: RideViewModel? { app?.ride }

    func buttons() -> [RemoteButton] {
        guard let ride, ride.phase == .riding else {
            return [RemoteButton("start", "Start ride"), .spacer]
        }
        return [
            RemoteButton("skip", "Skip"), RemoteButton("erg", ride.player.isErgPaused ? "ERG on" : "ERG off"),
            RemoteButton("down", "-5%"), RemoteButton("up", "+5%"),
            RemoteButton("pause", ride.player.isPaused ? "Resume" : "Pause"), RemoteButton("end", "End")
        ]
    }

    func status() async -> String {
        guard let ride else {
            return app?.training.todaysSessions.first.map { "Today: \($0.title)" } ?? "Rest day"
        }
        switch ride.phase {
        case .ready: return "\(ride.template.name)\nReady"
        case .finished: return "Ride saved"
        case .riding:
            let target = ride.player.targetWatts.map { "\($0)" } ?? "-"
            let power = ride.displayPower.map { "\($0)" } ?? "-"
            let label = ride.player.current?.label ?? ""
            return "\(label) \(Format.clock(ride.player.timeLeftInInterval))\n\(target) W / \(power) W"
        }
    }

    func perform(_ buttonID: String) async {
        guard let app else { return }
        switch buttonID {
        case "start":
            if let ride, ride.phase == .ready { ride.start() } else { await app.handle(.startRide); app.ride?.start() }
        case "skip": ride?.skipInterval()
        case "erg": ride?.toggleErg()
        case "down": ride?.adjustIntensity(up: false)
        case "up": ride?.adjustIntensity(up: true)
        case "pause": ride?.togglePause()
        case "end": ride?.finish()
        default: break
        }
    }
}

/// Today's ride for a strength session of similar load, and back.
@MainActor
final class SwapPage: RemotePage {
    let title = "Swap"
    let columns = 2
    private weak var app: AppSession?

    init(app: AppSession) { self.app = app }

    private var ride: PlannedSession? { app?.training.todaysSessions.first { $0.kind.isRide && $0.status == .planned } }
    private var swapped: PlannedSession? {
        app?.training.todaysSessions.first { $0.swap?.kind == .strength && $0.status == .planned }
    }

    func buttons() -> [RemoteButton] {
        if swapped != nil { return [RemoteButton("undo", "Undo swap"), RemoteButton("strength", "Start")] }
        return ride == nil ? [.spacer, .spacer] : [RemoteButton("swap", "To strength"), .spacer]
    }

    func status() async -> String {
        if let swapped { return "Strength today:\n\(swapped.title)" }
        return ride.map { "Today: \($0.title)\n\(Format.minutes($0.durationMinutes))" } ?? "No ride today"
    }

    func perform(_ buttonID: String) async {
        guard let app else { return }
        switch buttonID {
        case "swap":
            guard let ride, let week = app.training.week(containing: ride) else { return }
            let phase: StrengthPhase = week.phase == .base ? .foundation : .maintenance
            guard let strength = StrengthLibrary.closest(toTSS: ride.plannedTSS, preferring: phase) else { return }
            app.training.swap(.strength(templateID: strength.id, tss: strength.estimatedTSS), session: ride, reason: "swapped from the Edge")
        case "undo":
            if let swapped { app.training.revertSwap(session: swapped) }
        case "strength":
            app.startStrength(swapped)
        default: break
        }
    }
}
#endif
