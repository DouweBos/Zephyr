// Ride/Engine/RideStreams.swift
// Zephyr
//
// The ride's recording as the app shows it: each second's power, heart rate, cadence, distance and altitude, copied
// from the engine's recording as it grows, for the HUD's averages and graph.

import Foundation

struct RideStreams: Equatable {
    private(set) var time: [Int] = []
    private(set) var power: [Double] = []
    private(set) var heartRate: [Double] = []
    private(set) var cadence: [Double] = []
    private(set) var distance: [Double] = []
    private(set) var altitude: [Double] = []
    /// The ride's start on the wall clock.
    private(set) var startDate = Date.now

    var seconds: Int { power.count }

    mutating func append(_ more: RideRecording) {
        guard more.from == seconds else { return }
        time += more.time
        power += more.power
        heartRate += more.heartRate
        cadence += more.cadence
        distance += more.distance
        altitude += more.altitude
        startDate = Date(timeIntervalSince1970: more.start)
    }
}
