// Components/TrainingSummaryCards.swift
// Zephyr
//
// Progress cards: totals for a period with the on-plan streak, time in power zones, and recent power records.

import SwiftUI
import ZephyrKit

struct TotalsCard: View {
    let totals: (Int) -> ActivityTotals
    let streak: Int
    @State private var days = 7

    var body: some View {
        let value = totals(days)
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text("Totals").font(.cardTitle)
                Spacer()
                Picker("Period", selection: $days) {
                    Text("7 days").tag(7)
                    Text("4 weeks").tag(28)
                    Text("Year").tag(365)
                }
                .pickerStyle(.menu)
                .fixedSize()
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.xl) { tiles(value) }
                Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.xl, verticalSpacing: Theme.Spacing.md) {
                    GridRow { MetricTile(label: "Activities", value: "\(value.activities)")
                        MetricTile(label: "Time", value: Format.minutes(value.seconds / 60)) }
                    GridRow { MetricTile(label: "Distance", value: Self.kilometres(value.distanceM))
                        MetricTile(label: "Load", value: Format.tss(value.tss)) }
                }
            }
            Label(streakText, systemImage: streak > 0 ? "flame" : "calendar")
                .font(.subheadline)
                .foregroundStyle(streak > 0 ? Theme.textPrimary : Theme.textSecondary)
        }
        .card()
    }

    @ViewBuilder private func tiles(_ value: ActivityTotals) -> some View {
        MetricTile(label: "Activities", value: "\(value.activities)")
        MetricTile(label: "Time", value: Format.minutes(value.seconds / 60))
        MetricTile(label: "Distance", value: Self.kilometres(value.distanceM))
        MetricTile(label: "Climbing", value: "\(Int(value.elevationM.rounded())) m")
        MetricTile(label: "Load", value: Format.tss(value.tss))
    }

    private var streakText: String {
        switch streak {
        case 0: "Hit 75% of a week's plan to start a streak"
        case 1: "1 week on plan"
        default: "\(streak) weeks in a row on plan"
        }
    }

    static func kilometres(_ metres: Double) -> String { "\(Int((metres / 1000).rounded())) km" }
}

struct TimeInZonesCard: View {
    let seconds: [Int: Int]
    /// Seconds per heart-rate zone: beside the power zones, or alone for rides without power.
    var heartRate: [Int: Int] = [:]
    var period = "Last 4 weeks"

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Time in zones").font(.cardTitle)
                Spacer()
                Text(period).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            if seconds.isEmpty && heartRate.isEmpty {
                Text("Rides with power or heart rate fill this in.").font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            if !seconds.isEmpty {
                if !heartRate.isEmpty { groupTitle("Power") }
                bars(PowerZones.all, seconds, kind: "Zone")
            }
            if !heartRate.isEmpty {
                groupTitle("Heart rate")
                bars(HeartRateZones.all, heartRate, kind: "Heart rate zone")
            }
        }
        .card()
    }

    private func groupTitle(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
    }

    @ViewBuilder private func bars(_ zones: [Zone], _ values: [Int: Int], kind: String) -> some View {
        let total = max(values.values.reduce(0, +), 1)
        ForEach(zones) { zone in
            let value = values[zone.index] ?? 0
            HStack(spacing: Theme.Spacing.sm) {
                Text("Z\(zone.index)").font(.monoCaption).foregroundStyle(Theme.textSecondary).frame(width: 24, alignment: .leading)
                GeometryReader { proxy in
                    Capsule().fill(Theme.zone(index: zone.index))
                        .frame(width: max(proxy.size.width * Double(value) / Double(total), value > 0 ? 4 : 0))
                }
                .frame(height: 10)
                Text(Format.minutes(value / 60)).font(.monoCaption).frame(width: 64, alignment: .trailing)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(kind) \(zone.index), \(zone.name)")
            .accessibilityValue(Format.minutes(value / 60))
        }
    }
}

struct RecordsCard: View {
    let records: [PowerRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("New bests").font(.cardTitle)
                Spacer()
                Text("Last 4 weeks").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            if records.isEmpty {
                Text("No new power bests in the last four weeks. Tests and hard sessions are where they come from.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(records) { record in
                    HStack {
                        Image(systemName: "trophy").foregroundStyle(Theme.warning).accessibilityHidden(true)
                        Text(PowerCurve.label(for: record.seconds)).font(.rowTitle)
                        Spacer()
                        Text(Format.watts(record.watts)).font(.metricSmall)
                        Text("+\(Int((record.watts - record.previous).rounded())) W")
                            .font(.monoCaption)
                            .foregroundStyle(Theme.success)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .card()
    }
}

#Preview("Totals") {
    let app = AppSession.preview()
    TotalsCard(totals: { app.training.totals(days: $0) }, streak: app.training.weekStreak)
        .padding()
        .background(Theme.background)
}

#Preview("Time in zones") {
    let app = AppSession.preview()
    VStack {
        TimeInZonesCard(seconds: app.training.timeInZones(days: 28), heartRate: app.training.heartRateTimeInZones(days: 28))
        TimeInZonesCard(seconds: [:], heartRate: [1: 1200, 2: 3600, 3: 900, 4: 300], period: "This ride")
        TimeInZonesCard(seconds: [:])
    }
    .padding()
    .background(Theme.background)
}

#Preview("Records") {
    VStack {
        RecordsCard(records: [PowerRecord(seconds: 300, watts: 318, previous: 305), PowerRecord(seconds: 60, watts: 452, previous: 440)])
        RecordsCard(records: [])
    }
    .padding()
    .background(Theme.background)
}
