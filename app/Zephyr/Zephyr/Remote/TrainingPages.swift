// Remote/TrainingPages.swift
// Zephyr
//
// The Edge's training pages: control the indoor ride, or swap today's ride for strength.

#if os(macOS)
import Foundation
import ZephyrKit

/// Skip, pause ERG and ±5% for the ride in progress, in Zephyr Ride or the indoor ride; Start when there's none.
@MainActor
final class WorkoutPage: RemotePage {
    let title = "Workout"
    let columns = 2
    private let session: () -> AppSession?
    private var app: AppSession? { session() }

    init(app: @escaping () -> AppSession?) { session = app }

    /// The ride the Edge drives: Zephyr Ride's when one is open, else the indoor ride.
    private var ride: ActiveRide? {
        if let world = app?.zephyrRide { return .world(world) }
        return app?.ride.map(ActiveRide.indoor)
    }

    func buttons() -> [RemoteButton] {
        guard let ride, ride.isRiding else {
            return [RemoteButton("start", "Start ride"), .spacer]
        }
        // Virtual gears while they set the trainer (Zephyr Ride in SIM with shifting on).
        let gears = ride.gear == nil ? [] : [RemoteButton("gear_down", "Gear -"), RemoteButton("gear_up", "Gear +")]
        guard let player = ride.player else {
            return gears + [RemoteButton("pause", ride.isPaused ? "Resume" : "Pause"), RemoteButton("end", "End")]
        }
        return [
            RemoteButton("skip", "Skip"), RemoteButton("erg", player.isErgPaused ? "ERG on" : "ERG off"),
            RemoteButton("down", "-5%"), RemoteButton("up", "+5%")
        ] + gears + [RemoteButton("pause", ride.isPaused ? "Resume" : "Pause"), RemoteButton("end", "End")]
    }

    func status() async -> String {
        guard let ride else {
            return app?.training.todaysSessions.first.map { "Today: \($0.title)" } ?? "Rest day"
        }
        if ride.isReady { return "\(ride.title)\nReady" }
        if ride.isFinished { return "Ride saved" }
        let power = ride.displayPower.map { "\($0)" } ?? "-"
        let gear = ride.gear.map { " · gear \($0)" } ?? ""
        guard let player = ride.player else { return "\(ride.title)\n\(power) W\(gear)" }
        let target = player.targetWatts.map { "\($0)" } ?? "-"
        let label = player.current?.label ?? ""
        return "\(label) \(Format.clock(player.timeLeftInInterval))\n\(target) W / \(power) W"
    }

    func perform(_ buttonID: String) async {
        guard let app else { return }
        if buttonID.hasPrefix("gear_") {
            ride?.shift(up: buttonID == "gear_up")
            return
        }
        switch buttonID {
        case "start": await start(app)
        case "skip": ride?.skipInterval()
        case "erg": ride?.toggleErg()
        case "down": ride?.adjustIntensity(up: false)
        case "up": ride?.adjustIntensity(up: true)
        case "pause": ride?.togglePause()
        case "end": ride?.finish()
        default: break
        }
    }

    /// Starts the ride that's ready, or today's ride: in the world on its best route where the world renders.
    private func start(_ app: AppSession) async {
        if let ride, ride.isReady { return ride.start() }
        let session = app.training.todaysSessions.first { $0.kind.isRide }
        if AppTab.ridesInTheWorld, let template = session?.rideTemplate {
            await app.rideWorkoutNow(template: template, session: session)
            app.zephyrRide?.start()
        } else {
            await app.handle(.startRide)
            app.ride?.start()
        }
    }
}

/// Zephyr Ride's world ride or the indoor ride, as the Edge sees them.
@MainActor
enum ActiveRide {
    case world(ZephyrRideSession)
    case indoor(RideViewModel)

    var player: WorkoutPlayer? {
        switch self {
        case .world(let ride): ride.player
        case .indoor(let ride): ride.player
        }
    }
    var title: String {
        switch self {
        case .world(let ride): ride.title
        case .indoor(let ride): ride.template.name
        }
    }
    var displayPower: Int? {
        switch self {
        case .world(let ride): ride.displayPower
        case .indoor(let ride): ride.displayPower
        }
    }
    var isReady: Bool {
        switch self {
        case .world(let ride): ride.phase == .ready
        case .indoor(let ride): ride.phase == .ready
        }
    }
    var isRiding: Bool {
        switch self {
        case .world(let ride): ride.phase == .riding
        case .indoor(let ride): ride.phase == .riding
        }
    }
    var isFinished: Bool { !isReady && !isRiding }
    /// The virtual gear while it sets the trainer; the indoor ride has none.
    var gear: Int? {
        if case .world(let ride) = self { ride.shownGear } else { nil }
    }

    func shift(up: Bool) {
        if case .world(let ride) = self { ride.shift(up: up) }
    }
    var isPaused: Bool {
        switch self {
        case .world(let ride): ride.isPaused
        case .indoor(let ride): ride.player.isPaused
        }
    }

    func start() {
        switch self {
        case .world(let ride): ride.start()
        case .indoor(let ride): ride.start()
        }
    }
    func skipInterval() {
        switch self {
        case .world(let ride): ride.skipInterval()
        case .indoor(let ride): ride.skipInterval()
        }
    }
    func toggleErg() {
        switch self {
        case .world(let ride): ride.toggleErg()
        case .indoor(let ride): ride.toggleErg()
        }
    }
    func adjustIntensity(up: Bool) {
        switch self {
        case .world(let ride): ride.adjustIntensity(up: up)
        case .indoor(let ride): ride.adjustIntensity(up: up)
        }
    }
    func togglePause() {
        switch self {
        case .world(let ride): ride.togglePause()
        case .indoor(let ride): ride.togglePause()
        }
    }
    func finish() {
        switch self {
        case .world(let ride): ride.finish()
        case .indoor(let ride): ride.finish()
        }
    }
}

/// Today's ride for the strength session the planner offers in its place, and back.
@MainActor
final class SwapPage: RemotePage {
    let title = "Swap"
    let columns = 2
    private let session: () -> AppSession?
    private var app: AppSession? { session() }

    init(app: @escaping () -> AppSession?) { session = app }

    private var ride: PlannedSession? { app?.training.todaysSessions.first { $0.kind.isRide && $0.status == .planned } }
    private var swapped: PlannedSession? {
        app?.training.todaysSessions.first { $0.swap?.kind == .strength && $0.status == .planned }
    }

    /// The strength session the planner swaps today's ride for, as the plan's actions offer it.
    private var strengthSwap: SessionActions.StrengthSwap? { ride.flatMap { app?.training.actions(for: $0)?.strength } }

    func buttons() -> [RemoteButton] {
        if swapped != nil { return [RemoteButton("undo", "Undo swap"), RemoteButton("strength", "Start")] }
        return strengthSwap == nil ? [.spacer, .spacer] : [RemoteButton("swap", "To strength"), .spacer]
    }

    func status() async -> String {
        if let swapped { return "Strength today:\n\(swapped.title)" }
        return ride.map { "Today: \($0.title)\n\(Format.minutes($0.durationMinutes))" } ?? "No ride today"
    }

    func perform(_ buttonID: String) async {
        guard let app else { return }
        switch buttonID {
        case "swap":
            guard let ride, let strength = strengthSwap else { return }
            await app.training.swap(.strength(templateID: strength.templateID, tss: strength.tss), session: ride, reason: "swapped from the Edge")
        case "undo":
            if let swapped { await app.training.revertSwap(session: swapped) }
        case "strength":
            app.startStrength(swapped)
        default: break
        }
    }
}
#endif
