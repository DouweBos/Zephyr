// Domain/TrainingStore+RideReport.swift
// Zephyr
//
// The ride summary's report from the backend: nil offline, signed out or when the server can't answer.

import Foundation
import ZephyrKit

extension TrainingStore {
    func rideReport(for activity: Activity) async -> RideReport? {
        guard let api, canAsk() else { return nil }
        return try? await api.rideReport(activity)
    }
}
