// Ride/HUD/RideTopStrip.swift
// Zephyr
//
// The HUD's one strip at the top centre over the world: power the biggest number on screen with its zone under it,
// then heart rate, cadence, speed and the gear, and past a divider the ride's time and distance. Simple adds each
// number's ride average under it.

import SwiftUI
import ZephyrKit

/// What the strip shows, from the ride, so tests and previews can hold it still.
struct RideStripNumbers: Equatable {
    struct Item: Equatable, Identifiable {
        let label: String
        let symbol: String
        let value: String
        let unit: String
        /// Simple's ride average under it.
        var average: String?
        var id: String { label }
    }

    var power: Int?
    /// Power over FTP, for the zone bar; nil without a reading.
    var zoneFraction: Double?
    var wattsPerKg: Double?
    var live: [Item]
    var totals: [Item]

    init(power: Int?, ftp: Double, weightKg: Double, now: RideAverages, averages: RideAverages?, gear: Int?, distanceKm: Double,
         seconds: Int) {
        self.power = power
        zoneFraction = power.flatMap { ftp > 0 ? Double($0) / ftp : nil }
        wattsPerKg = power.flatMap { weightKg > 0 ? Double($0) / weightKg : nil }
        func whole(_ value: Int?) -> String { value.map(String.init) ?? "–" }
        func tenth(_ value: Double?) -> String { value.map { String(format: "%.1f", $0) } ?? "–" }
        live = [
            Item(label: "Heart rate", symbol: "heart.fill", value: whole(now.heartRate), unit: "bpm",
                 average: averages.map { whole($0.heartRate) }),
            Item(label: "Cadence", symbol: "arrow.triangle.2.circlepath", value: whole(now.cadence), unit: "rpm",
                 average: averages.map { whole($0.cadence) }),
            Item(label: "Speed", symbol: "speedometer", value: tenth(now.speed), unit: "km/h", average: averages.map { tenth($0.speed) })
        ]
        if let gear { live.append(Item(label: "Gear", symbol: "gearshape", value: "\(gear)", unit: "/ \(VirtualGears.count)")) }
        totals = [
            Item(label: "Time", symbol: "clock", value: Format.clock(seconds), unit: ""),
            Item(label: "Distance", symbol: "road.lanes", value: String(format: "%.1f", distanceKm), unit: "km")
        ]
        powerAverage = averages.map { whole($0.power) }
    }

    /// Simple's average power under the live number.
    var powerAverage: String?
}

extension RideStripNumbers {
    @MainActor init(ride: ZephyrRideSession, showsAverages: Bool) {
        self.init(power: ride.displayPower, ftp: ride.ftp, weightKg: ride.profile.weightKg,
                  now: RideAverages(power: ride.displayPower, heartRate: ride.metrics.heartRate.map { Int($0) },
                                    cadence: ride.metrics.cadence.map { Int($0) }, speed: ride.speed * 3.6),
                  averages: showsAverages ? ride.averages : nil, gear: ride.shownGear, distanceKm: ride.ridden / 1000,
                  seconds: ride.recorder.seconds)
    }
}

struct RideTopStrip: View {
    let numbers: RideStripNumbers
    /// A stand's size, read from a metre away.
    var large = false
    /// Time and distance; a narrow window leaves them out first.
    var showsTotals = true
    var tight = false

    var body: some View {
        HStack(alignment: .center, spacing: tight ? Theme.Spacing.md : Theme.Spacing.xl) {
            power
            divider
            ForEach(numbers.live) { item($0) }
            if showsTotals {
                divider
                ForEach(numbers.totals) { item($0) }
            }
        }
        .padding(.horizontal, tight ? Theme.Spacing.lg : Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
        .hudPanel(in: RoundedRectangle(cornerRadius: Theme.Radius.glass, style: .continuous))
        .fixedSize()
    }

    private var power: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                Text(numbers.power.map(String.init) ?? "–")
                    .font(large ? .metricStand : .metricDisplay)
                    .foregroundStyle(Theme.textPrimary)
                    .contentTransition(.numericText())
                Text("W").font(.cardTitle).foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: Theme.Spacing.sm) {
                Capsule()
                    .fill(numbers.zoneFraction.map(Theme.zone) ?? Theme.subtleFill)
                    .frame(width: 64, height: 6)
                if let perKg = numbers.wattsPerKg {
                    Text(String(format: "%.1f W/kg", perKg)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
                if let average = numbers.powerAverage {
                    Text("avg \(average)").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .frame(minWidth: large ? 200 : 168, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power")
        .accessibilityValue(numbers.power.map { "\($0) watts" } ?? "No reading")
    }

    private var divider: some View {
        Rectangle().fill(Theme.textSecondary.opacity(0.25)).frame(width: 1, height: 56).accessibilityHidden(true)
    }

    private func item(_ item: RideStripNumbers.Item) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(item.label.uppercased(), systemImage: item.symbol)
                .font(large ? .subheadline.weight(.semibold) : .sectionLabel)
                .foregroundStyle(item.symbol == "heart.fill" ? Theme.danger : Theme.textSecondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(item.value).font(large ? .metricStandLarge : .metricLarge).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Text(item.unit).font(.caption.weight(.medium)).foregroundStyle(Theme.textSecondary)
            }
            if let average = item.average {
                Text("avg \(average)").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.label)
        .accessibilityValue([item.value, item.unit, item.average.map { "average \($0)" }].compactMap(\.self).joined(separator: " "))
    }
}

extension RideStripNumbers {
    static let preview = RideStripNumbers(power: 243, ftp: 260, weightKg: 72,
                                          now: RideAverages(power: 243, heartRate: 151, cadence: 91, speed: 34.2), averages: nil,
                                          gear: nil, distanceKm: 18.4, seconds: 2124)
}

#Preview("Ride top strip") {
    VStack(spacing: Theme.Spacing.lg) {
        RideTopStrip(numbers: .preview)
        RideTopStrip(numbers: RideStripNumbers(power: 412, ftp: 260, weightKg: 72,
                                               now: RideAverages(power: 412, heartRate: 176, cadence: 104, speed: 41.8),
                                               averages: RideAverages(power: 212, heartRate: 142, cadence: 88, speed: 31.6),
                                               gear: 14, distanceKm: 18.4, seconds: 2124))
        RideTopStrip(numbers: RideStripNumbers(power: nil, ftp: 260, weightKg: 72,
                                               now: RideAverages(power: nil, heartRate: nil, cadence: nil, speed: 0), averages: nil,
                                               gear: nil, distanceKm: 0, seconds: 0))
    }
    .padding(40)
    .background(Theme.World.sky)
}
