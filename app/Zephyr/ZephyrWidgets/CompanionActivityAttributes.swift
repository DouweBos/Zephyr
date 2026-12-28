// ZephyrWidgets/CompanionActivityAttributes.swift
// Zephyr
//
// The Mac's ride as an iPhone Live Activity: compiled into the app, which starts and updates it, and the widgets, which
// draw it on the lock screen and in the Dynamic Island.

#if os(iOS)
import ActivityKit
import ZephyrKit

nonisolated struct CompanionActivityAttributes: ActivityAttributes {
    typealias ContentState = CompanionLiveState

    /// The Mac's ride it follows; a new ride is a new activity.
    var rideID: String
}
#endif
