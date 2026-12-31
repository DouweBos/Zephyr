// Ride/Lobby/LobbyModel.swift
// Zephyr
//
// The lobby's three ways to start and what's picked: a card selects, the one Ride button starts it.

import Foundation
import Observation
import ZephyrKit

/// Ride with a pacer, free ride a route (or roam), or start a workout.
enum LobbyMode: String, CaseIterable, Identifiable {
    case pacer, freeRide, workout

    var id: Self { self }

    var title: String {
        switch self {
        case .pacer: "Ride with a pacer"
        case .freeRide: "Free ride"
        case .workout: "Start a workout"
        }
    }

    var symbol: String {
        switch self {
        case .pacer: "person.3.fill"
        case .freeRide: "map.fill"
        case .workout: "bolt.heart.fill"
        }
    }
}

/// What Ride starts.
enum LobbySelection: Equatable {
    case pacer(Pacer)
    case route(Route)
    case roam(fromMarketSquare: Bool)
    case workout(WorkoutTemplate, PlannedSession?)

    static func == (a: LobbySelection, b: LobbySelection) -> Bool {
        switch (a, b) {
        case (.pacer(let x), .pacer(let y)): x.id == y.id
        case (.route(let x), .route(let y)): x.id == y.id
        case (.roam(let x), .roam(let y)): x == y
        case (.workout(let x, _), .workout(let y, _)): x.id == y.id
        default: false
        }
    }
}

@MainActor
@Observable
final class LobbyModel {
    private(set) var mode: LobbyMode
    private(set) var selection: LobbySelection?
    /// The last pick on each tile, so switching back keeps it.
    @ObservationIgnored private var picks: [LobbyMode: LobbySelection] = [:]
    @ObservationIgnored private let defaults: [LobbyMode: LobbySelection]

    /// A waiting workout opens the workout tile; otherwise the pacer tile, on the suggested or first Endurance pacer.
    init(pacers: [Pacer], workout: (template: WorkoutTemplate, session: PlannedSession?)?, fallbackWorkout: WorkoutTemplate?) {
        var defaults: [LobbyMode: LobbySelection] = [.freeRide: .roam(fromMarketSquare: false)]
        if let pacer = pacers.first(where: \.suggested) ?? pacers.first(where: { $0.zone == "Endurance" }) ?? pacers.first {
            defaults[.pacer] = .pacer(pacer)
        }
        if let workout {
            defaults[.workout] = .workout(workout.template, workout.session)
        } else if let fallbackWorkout {
            defaults[.workout] = .workout(fallbackWorkout, nil)
        }
        self.defaults = defaults
        mode = workout == nil ? .pacer : .workout
        selection = defaults[mode]
    }

    func pick(_ mode: LobbyMode) {
        guard mode != self.mode else { return }
        self.mode = mode
        selection = picks[mode] ?? defaults[mode]
    }

    func select(_ selection: LobbySelection) {
        self.selection = selection
        picks[mode] = selection
    }

    func isSelected(_ candidate: LobbySelection) -> Bool { selection == candidate }

    /// Starts what's selected.
    func ride(in app: AppSession) {
        guard let selection else { return }
        switch selection {
        case .pacer(let pacer):
            Task { await app.rideWithPacer(pacer) }
        case .route(let route):
            Task { await app.startZephyrRideWhenReady(route: route) }
        case .roam(let fromMarketSquare):
            app.startZephyrRide(route: AppSession.freeRideStart.route, fromMarketSquare: fromMarketSquare)
        case .workout(let template, let session):
            Task { await app.rideWorkoutNow(template: template, session: session) }
        }
    }
}

extension LobbyModel {
    /// The lobby as `app` opens it: its pacers and the waiting workout, or today's planned ride.
    convenience init(app: AppSession) {
        let today = app.todaysRideToStart
        let waiting = app.zephyrRideWorkout.map { (template: $0.template, session: $0.session) }
            ?? today.map { (template: $0.template, session: Optional($0.session)) }
        self.init(pacers: app.pacers(), workout: waiting, fallbackWorkout: WorkoutLibrary.families.first { $0.category == .endurance })
        if let mode = LaunchOptions.lobbyMode.flatMap(LobbyMode.init(rawValue:)) { pick(mode) }
    }
}
