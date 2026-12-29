// Ride/RouteWarmUp.swift
// Zephyr
//
// Builds the island and its routes off the main thread at launch; screens that lay out routes wait for it rather than
// building them on the main thread themselves.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class RouteWarmUp {
    static let shared = RouteWarmUp()

    private(set) var isReady = false
    @ObservationIgnored private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        task = Task {
            await Task.detached(priority: .userInitiated) { _ = RouteLibrary.all }.value
            isReady = true
        }
    }

    /// Returns once the routes are built.
    func ready() async {
        start()
        await task?.value
    }
}
