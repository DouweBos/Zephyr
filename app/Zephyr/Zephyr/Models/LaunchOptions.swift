// Models/LaunchOptions.swift
// Zephyr
//
// Dev launch flags, so agents and UI tests can drive the app headlessly.

import Foundation
import SwiftUI
import ZephyrKit

enum LaunchOptions {
    private static var defaults: UserDefaults { .standard }

    /// `-ZephyrMock YES`: fixtures, mock providers, weather, trainer and sign-in; no network.
    static var isMock: Bool { defaults.bool(forKey: "ZephyrMock") }
    /// `-ZephyrTelemetry YES` (Debug) lets a build with a PostHog key send; Debug sends nothing otherwise, the mock never.
    static var telemetry: Bool { defaults.bool(forKey: "ZephyrTelemetry") }
    static var tab: AppTab? { defaults.string(forKey: "ZephyrTab").flatMap(AppTab.init(rawValue:)) }
    /// `-ZephyrOpenSession today` opens today's first session.
    static var openSession: String? { defaults.string(forKey: "ZephyrOpenSession") }
    static var action: ZephyrAction? { defaults.string(forKey: "ZephyrAction").flatMap(ZephyrAction.init(rawValue:)) }
    static var forceOnboarding: Bool { defaults.bool(forKey: "ZephyrOnboarding") }
    static var signedIn: Bool { defaults.object(forKey: "ZephyrSignedIn") == nil || defaults.bool(forKey: "ZephyrSignedIn") }
    /// The mock's riders signed in on this Mac (1–3: Sam, Alex, Robin), and the one to start as, skipping "Who's riding?".
    static var riders: Int { min(3, max(1, defaults.integer(forKey: "ZephyrRiders"))) }
    static var rider: String? { defaults.string(forKey: "ZephyrRider")?.lowercased() }
    /// `-ZephyrRoute <route id>` opens Zephyr Ride on that route, `free-ride`, or `workout` (today's ride on its best
    /// route), riding straight away with the mock.
    static var route: String? { defaults.string(forKey: "ZephyrRoute") }
    /// `-ZephyrRouteKm <km>` starts that ride part-way along, say up a climb.
    static var routeKm: Double? { defaults.object(forKey: "ZephyrRouteKm") == nil ? nil : defaults.double(forKey: "ZephyrRouteKm") }
    /// `-ZephyrLobby pacer|freeRide|workout` opens Zephyr Ride's lobby on that way to start; `events` on All events.
    static var lobbyMode: String? { defaults.string(forKey: "ZephyrLobby") }
    /// `-ZephyrLobbyRoutes table` shows the free ride tile's routes as the table rather than cards.
    static var lobbyRouteTable: Bool { defaults.string(forKey: "ZephyrLobbyRoutes") == "table" }
    /// `-ZephyrGarage YES` (Debug) opens the Garage from Zephyr Ride's lobby once it shows.
    static var garage: Bool {
        #if DEBUG
        defaults.bool(forKey: "ZephyrGarage")
        #else
        false
        #endif
    }
    /// `-ZephyrPacer <name|id|W/kg>` starts in that pacer's group on their route (`Marit`, `902`, `2.8`).
    static var pacer: String? { defaults.string(forKey: "ZephyrPacer") }
    /// `-ZephyrRideWorkout today|<template id>` starts that workout 30 s into a `-ZephyrRoute` ride, as from the controls.
    /// `-ZephyrMockSensors YES`: the mock trainer, power meter and cadence sensor start paired (and every mock ride pairs them).
    static var mockSensors: Bool { defaults.bool(forKey: "ZephyrMockSensors") }
    /// `-ZephyrMockRoadFeel YES`: the mock trainer shakes like a NEO, logging each road feel it's sent.
    static var mockRoadFeel: Bool { defaults.bool(forKey: "ZephyrMockRoadFeel") }
    /// `-ZephyrRideQuality full|balanced|saver` (Debug) holds an iPad or iPhone ride at that tier, as heat would set it.
    static var rideQuality: RideQuality? {
        #if DEBUG
        switch defaults.string(forKey: "ZephyrRideQuality") {
        case "full": .full
        case "balanced": .balanced
        case "saver": .saver
        default: nil
        }
        #else
        nil
        #endif
    }
    /// `-ZephyrHealth YES` (mock only) starts with Health readings on: the fixture watch's low-HRV week.
    static var health: Bool { defaults.bool(forKey: "ZephyrHealth") }
    /// `-ZephyrCalendar YES|denied` (mock only) starts Plan in your calendar on, or with calendar access refused.
    static var calendar: String? { defaults.string(forKey: "ZephyrCalendar") }
    /// `-ZephyrSettingsPage sensors` opens Settings' Trainer and sensors page.
    static var settingsPage: String? { defaults.string(forKey: "ZephyrSettingsPage") }
    /// `-ZephyrClaudeAccount NO` (mock) starts with no Claude account, to see the assistant ask for one.
    static var claudeAccount: Bool { defaults.object(forKey: "ZephyrClaudeAccount") == nil || defaults.bool(forKey: "ZephyrClaudeAccount") }
    /// `-ZephyrClaudeCLI <path>` (Debug) runs that `claude` when the build bundled none.
    static var claudeCLI: String? { defaults.string(forKey: "ZephyrClaudeCLI") }
    static var rideWorkout: String? { defaults.string(forKey: "ZephyrRideWorkout") }
    /// `-ZephyrRideSpeed <n>` (Debug, mock only) runs Zephyr Ride and the mock trainer n times faster, to ride a whole
    /// workout in minutes.
    static var rideSpeed: Int {
        #if DEBUG
        isMock ? min(60, max(1, defaults.integer(forKey: "ZephyrRideSpeed"))) : 1
        #else
        1
        #endif
    }
    /// `-ZephyrRideScript "30 workout today; 600 free; 900 end; fit /tmp/ride.fit; done"` (Debug, mock only) plays
    /// timed actions against a `-ZephyrRoute` ride, as the controls would.
    static var rideScript: RideScript? {
        #if DEBUG
        isMock ? defaults.string(forKey: "ZephyrRideScript").map(RideScript.init) : nil
        #else
        nil
        #endif
    }
    /// `-ZephyrLevelUpIn <minutes>` (Debug, mock only) starts Zephyr Ride that many minutes of riding short of a level.
    static var levelUpIn: Int? {
        #if DEBUG
        isMock && defaults.object(forKey: "ZephyrLevelUpIn") != nil ? defaults.integer(forKey: "ZephyrLevelUpIn") : nil
        #else
        nil
        #endif
    }
    /// `-ZephyrEvent next-race|next-group-ride|next-group-workout|<event id>` joins that event of Zephyr Ride's calendar.
    static var event: String? { defaults.string(forKey: "ZephyrEvent") }
    /// `-ZephyrEventPenS <seconds>` (Debug, mock only): the pen counts down this long instead of to the real start.
    static var eventPenSeconds: Double? {
        #if DEBUG
        isMock ? (defaults.object(forKey: "ZephyrEventPenS") == nil ? 20 : defaults.double(forKey: "ZephyrEventPenS")) : nil
        #else
        nil
        #endif
    }
    /// `-ZephyrImportGPX <path>` (Debug) imports that GPX file at launch and rides it.
    static var importGPX: URL? {
        #if DEBUG
        defaults.string(forKey: "ZephyrImportGPX").map { URL(fileURLWithPath: $0) }
        #else
        nil
        #endif
    }
    /// `-ZephyrImportCache <folder>` (Debug) keeps imported routes and their tiles there; the mock imports only with it.
    static var importCache: URL? {
        #if DEBUG
        defaults.string(forKey: "ZephyrImportCache").map { URL(fileURLWithPath: $0, isDirectory: true) }
        #else
        nil
        #endif
    }
    /// `-ZephyrBuildRoute "lat,lon;lat,lon;…[;loop][;build]"` (Debug) opens the route builder on those points, routed in
    /// turn; `loop` closes it and `build` builds its island and rides it. The mock routes only with `-ZephyrImportCache`.
    static var buildRoute: RouteBuilderLaunch? {
        #if DEBUG
        defaults.string(forKey: "ZephyrBuildRoute").flatMap(RouteBuilderLaunch.init)
        #else
        nil
        #endif
    }
    /// `-ZephyrWorldAssets <path to world/assets>`: the models the ride engine dresses the world with, for a build
    /// that neither bundles them nor sits in its repository.
    static var worldAssets: URL? { defaults.string(forKey: "ZephyrWorldAssets").map { URL(fileURLWithPath: $0) } }
    /// `-ZephyrMockOffline YES`: the mock fills its first cache, then every request fails as offline.
    static var mockOffline: Bool { defaults.bool(forKey: "ZephyrMockOffline") }
    /// `-ZephyrMockBackend <path to zephyr-mock-backend.js>` for the mock when the build has moved away from its repository.
    static var mockBackend: URL? { defaults.string(forKey: "ZephyrMockBackend").map { URL(fileURLWithPath: $0) } }
    /// Where the mock keeps a ride's checkpoint, and what to do with one found at launch (`resume`, `save`, `discard`).
    static var checkpointFolder: URL? { defaults.string(forKey: "ZephyrCheckpointFolder").map { URL(fileURLWithPath: $0) } }
    static var unfinishedRide: String? { defaults.string(forKey: "ZephyrUnfinishedRide") }
    /// Where the mock keeps ride galleries' stills (`-ZephyrGalleryFolder <path>`), else a scratch folder.
    static var galleryFolder: URL? { defaults.string(forKey: "ZephyrGalleryFolder").map { URL(fileURLWithPath: $0) } }
    static var zwiftFolder: URL? { defaults.string(forKey: "ZephyrZwiftFolder").map { URL(fileURLWithPath: $0) } }

    static var appearance: ColorScheme? {
        switch defaults.string(forKey: "ZephyrAppearance") {
        case "dark": .dark
        case "light": .light
        default: nil
        }
    }

    /// True while the app is the host of a test run: it shows no window and never takes focus.
    static var hostsTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    /// True while running inside Xcode previews or unit tests, where nothing should touch disk or network.
    static var isSandboxed: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}

enum ZephyrPreferences {
    enum Key {
        static let receivesBetaUpdates = "ZephyrReceivesBetaUpdates"
        static let appearance = "ZephyrAppearancePreference"
        static let autoSyncZwift = "ZephyrAutoSyncZwift"
        static let autoSendGarmin = "ZephyrAutoSendGarmin"
        static let ridesFullScreen = "ZephyrRidesFullScreen"
        /// Rides open in the flat ride view rather than Zephyr World (also `-ZephyrRidesFlat YES`); this Mac's choice.
        static let ridesFlat = "ZephyrRidesFlat"
        /// An iPad's or iPhone's fixed ride frame rate: `RideFrameRate`'s raw value.
        static let rideFrameRate = "ZephyrRideFrameRate"
        static let showsNameTags = "ZephyrShowsNameTags"
        static let rideHUDLayout = "ZephyrRideHUDLayout"
        /// Zephyr Ride's time of day and weather (`WorldClock`, `WorldWeather` raw values; also launch flags, e.g.
        /// `-ZephyrWorldClock night -ZephyrWorldWeather rain`), and its sound.
        static let worldClock = "ZephyrWorldClock"
        static let worldWeather = "ZephyrWorldWeather"
        static let rideVolume = "ZephyrRideVolume"
        static let rideSound = "ZephyrRideSound"
        /// Every ride starts muted, whatever played last; this Mac's choice, so it holds across launches and riders.
        static let ridesStartMuted = "ZephyrRidesStartMuted"
        /// The trainer feel (`TrainerFeel`), kept between rides on this Mac; also launch flags, e.g. `-ZephyrTrainerDifficulty 1`.
        static let trainerDifficulty = "ZephyrTrainerDifficulty"
        static let descentFeel = "ZephyrDescentFeel"
        static let steadyClimb = "ZephyrSteadyClimb"
        static let virtualShifting = "ZephyrVirtualShifting"
        static let roadFeel = "ZephyrRoadFeel"
        static let roadFeelStrength = "ZephyrRoadFeelStrength"
        /// A paired power meter supplies ride power (on unless turned off).
        static let usesPowerMeter = "ZephyrUsesPowerMeter"
        /// Which shifter button does what (`ShifterBindings`, JSON).
        static let shifterBindings = "ZephyrShifterBindings"
        /// Zephyr Ride's camera (`RideCamera` raw value), kept for the next ride.
        static let rideCamera = "ZephyrRideCamera"
    }

    static func rideCamera(in defaults: UserDefaults = .standard) -> RideCamera {
        defaults.string(forKey: Key.rideCamera).flatMap(RideCamera.init(rawValue:)) ?? .chase
    }

    static func trainerFeel(in defaults: UserDefaults = .standard) -> TrainerFeel {
        TrainerFeel(difficulty: defaults.number(forKey: Key.trainerDifficulty) ?? TrainerFeel.defaultDifficulty,
                    descentShare: defaults.number(forKey: Key.descentFeel) ?? TrainerFeel.defaultDescentShare,
                    steadyClimb: defaults.flag(forKey: Key.steadyClimb) ?? false,
                    virtualShifting: defaults.flag(forKey: Key.virtualShifting) ?? false,
                    roadFeel: defaults.flag(forKey: Key.roadFeel) ?? true,
                    roadFeelStrength: defaults.number(forKey: Key.roadFeelStrength) ?? 1)
    }

    static func save(_ feel: TrainerFeel, in defaults: UserDefaults = .standard) {
        defaults.set(feel.difficulty, forKey: Key.trainerDifficulty)
        defaults.set(feel.descentShare, forKey: Key.descentFeel)
        defaults.set(feel.steadyClimb, forKey: Key.steadyClimb)
        defaults.set(feel.virtualShifting, forKey: Key.virtualShifting)
        defaults.set(feel.roadFeel, forKey: Key.roadFeel)
        defaults.set(feel.roadFeelStrength, forKey: Key.roadFeelStrength)
    }

    static func usesPowerMeter(in defaults: UserDefaults = .standard) -> Bool {
        defaults.flag(forKey: Key.usesPowerMeter) ?? true
    }

    static var receivesBetaUpdates: Bool { UserDefaults.standard.bool(forKey: Key.receivesBetaUpdates) }
    /// On unless turned off: rides take the whole screen, as Zwift's do.
    static var ridesFullScreen: Bool { UserDefaults.standard.flag(forKey: Key.ridesFullScreen) ?? true }
    static func ridesFlat(in defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: Key.ridesFlat) }
    static func setRidesFlat(_ flat: Bool, in defaults: UserDefaults = .standard) { defaults.set(flat, forKey: Key.ridesFlat) }
}

enum AppConfig {
    static var apiBaseURL: URL {
        let value = Bundle.main.object(forInfoDictionaryKey: "ZephyrAPIBaseURL") as? String
        return URL(string: value?.isEmpty == false ? value! : "https://zephyr.houwert.dev")!
    }

    static var clerkPublishableKey: String? {
        let value = Bundle.main.object(forInfoDictionaryKey: "ZephyrClerkPublishableKey") as? String
        return value?.isEmpty == false ? value : nil
    }

    /// Empty unless the release build fills `ZEPHYR_POSTHOG_KEY`: no key, nothing is ever sent.
    static var postHogKey: String? {
        let value = Bundle.main.object(forInfoDictionaryKey: "ZephyrPostHogKey") as? String
        return value?.isEmpty == false ? value : nil
    }

    static var postHogHost: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "ZephyrPostHogHost") as? String
        return value?.isEmpty == false ? value! : "https://eu.i.posthog.com"
    }
}

/// The route builder's points and options from `-ZephyrBuildRoute`.
struct RouteBuilderLaunch: Equatable {
    let points: [GeoPoint]
    let shape: RouteShape
    let build: Bool

    init?(_ text: String) {
        let parts = text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        points = parts.compactMap { part in
            let ll = part.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return ll.count == 2 ? GeoPoint(lat: ll[0], lon: ll[1]) : nil
        }
        shape = parts.contains("loop") ? .loop : .outAndBack
        build = parts.contains("build")
        guard !points.isEmpty else { return nil }
    }
}
