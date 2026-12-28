// Ride/RideHUDLayout.swift
// Zephyr
//
// The ride's two HUD layouts: Simple, the big numbers and the ride's averages with nothing to set up, and Advanced,
// every panel with a graph of the whole ride's power and heart rate. Over the world and in the flat ride view alike.

import SwiftUI
import ZephyrKit

enum RideHUDLayout: String, CaseIterable, Identifiable {
    case simple, advanced

    var id: String { rawValue }
    var title: String { self == .simple ? "Simple" : "Advanced" }
    /// The other layout, which the controls' button and V switch to.
    var toggled: RideHUDLayout { self == .simple ? .advanced : .simple }
    /// Today's full panels stay the default.
    static let standard = RideHUDLayout.advanced
}

/// The ride so far, averaged: what Simple shows beside the numbers.
struct RideAverages: Equatable {
    var power: Int?
    var heartRate: Int?
    var cadence: Int?
    /// km/h.
    var speed: Double?

    /// Power counts every second (coasting too, as a head unit's average does); heart rate and cadence skip a strap's
    /// or sensor's silence.
    init(recorder: RideRecorder, ridden: Double) {
        let seconds = recorder.seconds
        guard seconds > 0 else { return }
        func mean(_ values: [Double]) -> Int? {
            let sent = values.filter { $0 > 0 }
            return sent.isEmpty ? nil : Int((sent.reduce(0, +) / Double(sent.count)).rounded())
        }
        power = Int((recorder.power.reduce(0, +) / Double(seconds)).rounded())
        heartRate = mean(recorder.heartRate)
        cadence = mean(recorder.cadence)
        speed = ridden / Double(seconds) * 3.6
    }

    init(power: Int?, heartRate: Int?, cadence: Int?, speed: Double?) {
        self.power = power
        self.heartRate = heartRate
        self.cadence = cadence
        self.speed = speed
    }
}

extension ZephyrRideSession {
    var averages: RideAverages { RideAverages(recorder: recorder, ridden: ridden) }

    /// The ride so far as streams, for the Advanced layout's graph.
    var streamsSoFar: ActivityStreams {
        let n = recorder.seconds
        return ActivityStreams(time: recorder.time.count == n ? recorder.time : Array(0..<n), power: recorder.power,
                               heartRate: recorder.heartRate, altitude: recorder.altitude.count == n ? recorder.altitude : nil)
    }
}

/// Simple's one panel: power in the hero numerals, heart rate, cadence and speed large, the ride's averages under them,
/// and the distance and time.
struct SimpleRideNumbers: View {
    let now: RideAverages
    let averages: RideAverages
    var gear: Int?
    let distanceKm: Double
    let seconds: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xl) { live }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) { live }
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xl) { ride }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) { ride }
            }
        }
        .padding(Theme.Spacing.lg)
        .rideSurface()
    }

    @ViewBuilder private var live: some View {
        metric("Power", now.power.map(String.init) ?? "–", "W", font: .metricHero)
        metric("Heart rate", now.heartRate.map(String.init) ?? "–", "bpm", font: .metricLarge)
        metric("Cadence", now.cadence.map(String.init) ?? "–", "rpm", font: .metricLarge)
        metric("Speed", now.speed.map { String(format: "%.1f", $0) } ?? "–", "km/h", font: .metricLarge)
        if let gear { metric("Gear", "\(gear)", "/ \(VirtualGears.count)", font: .metricLarge) }
    }

    @ViewBuilder private var ride: some View {
        metric("Avg power", averages.power.map(String.init) ?? "–", "W", font: .metric)
        metric("Avg heart rate", averages.heartRate.map(String.init) ?? "–", "bpm", font: .metric)
        metric("Avg cadence", averages.cadence.map(String.init) ?? "–", "rpm", font: .metric)
        metric("Avg speed", averages.speed.map { String(format: "%.1f", $0) } ?? "–", "km/h", font: .metric)
        metric("Distance", String(format: "%.1f", distanceKm), "km", font: .metric)
        metric("Time", Format.clock(seconds), "", font: .metric)
    }

    private func metric(_ label: String, _ value: String, _ unit: String, font: Font) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(font).foregroundStyle(Theme.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
                Text(unit).font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension SimpleRideNumbers {
    init(ride: ZephyrRideSession) {
        self.init(now: RideAverages(power: ride.displayPower, heartRate: ride.metrics.heartRate.map { Int($0) },
                                    cadence: ride.metrics.cadence.map { Int($0) }, speed: ride.speed * 3.6),
                  averages: ride.averages, gear: ride.shownGear, distanceKm: ride.ridden / 1000, seconds: ride.recorder.seconds)
    }
}

/// Advanced's graph of the whole ride so far: power and heart rate over the elevation ridden.
struct RideGraphPanel: View {
    let streams: ActivityStreams
    var width: CGFloat? = 360

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("THIS RIDE").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            if streams.time.count > 1 {
                RideTraceChart(streams: streams, height: 96)
            } else {
                Text("The ride's power and heart rate draw here as you go.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 96, alignment: .center)
            }
        }
        .padding(Theme.Spacing.md)
        .frame(width: width)
        .rideSurface()
    }
}

/// Simple over the world: the numbers top left, the event's card, then the workout and the junction, the controls.
struct SimpleRideOverlay<Controls: View>: View {
    let ride: ZephyrRideSession
    @ViewBuilder let controls: Controls

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            HStack(alignment: .top) {
                SimpleRideNumbers(ride: ride).frame(maxWidth: 760, alignment: .leading)
                Spacer()
                RideEventSide(ride: ride)
            }
            Spacer()
            if let junction = ride.junctionAhead {
                JunctionCard(name: junction.name, metres: junction.metres, turn: ride.nextTurn ?? .straight) { ride.setTurn($0) }
            }
            RideWorkoutSection(ride: ride)
            controls
        }
    }
}

private extension ActivityStreams {
    static func previewRide(minutes: Int) -> ActivityStreams {
        let seconds = Array(0..<(minutes * 60))
        return ActivityStreams(time: seconds, power: seconds.map { 200 + 80 * sin(Double($0) / 240) },
                               heartRate: seconds.map { 128 + 22 * sin(Double($0) / 240 - 0.5) },
                               altitude: seconds.map { 20 + 60 * max(0, sin(Double($0) / 700)) })
    }
}

#Preview("Simple ride numbers") {
    SimpleRideNumbers(now: RideAverages(power: 243, heartRate: 151, cadence: 91, speed: 34.2),
                      averages: RideAverages(power: 212, heartRate: 142, cadence: 88, speed: 31.6), gear: 14,
                      distanceKm: 18.4, seconds: 2124)
        .padding()
        .background(Theme.World.sky)
}

#Preview("Ride graph panel") {
    VStack(spacing: Theme.Spacing.md) {
        RideGraphPanel(streams: .previewRide(minutes: 35))
        RideGraphPanel(streams: ActivityStreams(time: []))
    }
    .padding()
    .background(Theme.World.sky)
}
