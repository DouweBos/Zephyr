// Commands/ZephyrAction.swift
// Zephyr
//
// App-wide actions that menus, shortcuts and `-ZephyrAction` dispatch through `AppSession.handle(_:)`.

import Foundation

enum ZephyrAction: String, CaseIterable {
    case startRide
    case startStrength
    case replanTired
    /// Applies "Shape your training"'s nudges from today forward; clearing returns the plan to its focus.
    case applyNudges
    case clearNudges
    case shuffleToday
    case importActivities
    case syncNow
    case sendWorkouts
    case refreshWeather
    case signOut
    /// Shows or hides the assistant beside the screen (Mac).
    case toggleAssistant
    /// Mutes the ride under way, or brings its sound back (M, Ride › Mute Sound, the speaker button).
    case toggleRideSound

    /// Everything but signing out and the ride's sound touches the rider's own plan, rides or location, so it needs
    /// an account.
    var isPersonal: Bool { self != .signOut && self != .toggleRideSound }
}
