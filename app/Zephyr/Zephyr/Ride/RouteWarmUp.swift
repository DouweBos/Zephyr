// Ride/RouteWarmUp.swift
// Zephyr
//
// Builds the island and its routes off the main thread at launch; screens that lay out routes wait for it rather than
// building them on the main thread themselves. The world riders' routes follow, so a ride with no world drawn has them.

import Foundation
import Observation
import RideEngineC
import ZephyrKit

@MainActor
@Observable
final class RouteWarmUp {
    static let shared = RouteWarmUp()

    private(set) var isReady = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var riders: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        task = Task {
            await Task.detached(priority: .userInitiated) { _ = EngineRoutes.all }.value
            isReady = true
        }
        riders = Task {
            await task?.value
            await Task.detached(priority: .utility) { _ = ride_engine_prepare_world_riders() }.value
        }
    }

    /// Returns once the routes are built.
    func ready() async {
        start()
        await task?.value
    }

    /// Returns once the world riders' routes are built too.
    func worldRidersReady() async {
        start()
        await riders?.value
    }
}
