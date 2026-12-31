// Ride/RideConditions.swift
// Zephyr
//
// A ride's time of day, weather and sound, as the rider set them in Settings or the ride's controls: kept between
// rides, changeable mid-ride, and never a change in resistance or speed.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class RideConditions {
    private(set) var clock: WorldClock
    private(set) var weather: WorldWeather
    /// 0 to 1, shared out by the sound mode.
    private(set) var volume: Double
    private(set) var sound: SoundMode
    /// "Sound off" or "Sound on" for a moment after muting or unmuting.
    private(set) var soundNote: String?
    /// What unmuting goes back to.
    @ObservationIgnored private var audible: SoundMode
    @ObservationIgnored private var noteTask: Task<Void, Never>?
    @ObservationIgnored private var director: AtmosphereDirector
    @ObservationIgnored private let defaults: UserDefaults

    static let defaultClock = WorldClock.cycle
    static let defaultWeather = WorldWeather.clear
    static let defaultVolume = 0.7
    static let defaultSound = SoundMode.on

    /// `forecast` is the hour of today's forecast nearest now, for Today's weather.
    /// `startsMuted` opens the ride silent; unmuting brings back the sound last chosen (On or Chimes only).
    init(forecast: HourlyForecast? = nil, defaults: UserDefaults = .standard, startsMuted: Bool = false) {
        self.defaults = defaults
        let clock = defaults.string(forKey: ZephyrPreferences.Key.worldClock).flatMap(WorldClock.init) ?? Self.defaultClock
        let weather = defaults.string(forKey: ZephyrPreferences.Key.worldWeather).flatMap(WorldWeather.init) ?? Self.defaultWeather
        self.clock = clock
        self.weather = weather
        volume = defaults.object(forKey: ZephyrPreferences.Key.rideVolume) as? Double ?? Self.defaultVolume
        let sound = defaults.string(forKey: ZephyrPreferences.Key.rideSound).flatMap(SoundMode.init) ?? Self.defaultSound
        self.sound = startsMuted ? .off : sound
        audible = sound == .off ? .on : sound
        director = AtmosphereDirector(clock: clock, weather: weather, forecast: forecast)
    }

    var atmosphere: Atmosphere { director.atmosphere(at: .now) }
    var isMuted: Bool { sound == .off }

    func step(dt: Double) {
        director.step(dt: dt)
    }

    func setClock(_ clock: WorldClock) {
        self.clock = clock
        director.clock = clock
        defaults.set(clock.rawValue, forKey: ZephyrPreferences.Key.worldClock)
    }

    func setWeather(_ weather: WorldWeather) {
        self.weather = weather
        director.weather = weather
        defaults.set(weather.rawValue, forKey: ZephyrPreferences.Key.worldWeather)
    }

    func setVolume(_ volume: Double) {
        self.volume = min(1, max(0, volume))
        defaults.set(self.volume, forKey: ZephyrPreferences.Key.rideVolume)
    }

    func setSound(_ sound: SoundMode) {
        self.sound = sound
        if sound != .off { audible = sound }
        defaults.set(sound.rawValue, forKey: ZephyrPreferences.Key.rideSound)
    }

    /// Off, or back to what played before (On or Chimes only), with a short note over the ride.
    func toggleMute() {
        setSound(isMuted ? audible : .off)
        soundNote = isMuted ? "Sound off" : "Sound on"
        noteTask?.cancel()
        noteTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.noteSeconds))
            guard !Task.isCancelled else { return }
            self?.soundNote = nil
        }
    }

    static let noteSeconds = 1.5
}
