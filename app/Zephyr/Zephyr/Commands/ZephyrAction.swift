// Commands/ZephyrAction.swift
// Zephyr
//
// App-wide actions that menus, shortcuts and `-ZephyrAction` dispatch through `AppSession.handle(_:)`.

import Foundation

enum ZephyrAction: String, CaseIterable {
    case startRide
    case startStrength
    case replanTired
    case shuffleToday
    case importActivities
    case syncNow
    case sendWorkouts
    case refreshWeather
    case signOut
}
