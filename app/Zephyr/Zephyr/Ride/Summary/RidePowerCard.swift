// Ride/Summary/RidePowerCard.swift
// Zephyr
//
// The summary's power: the ride's best 5 s, 1, 5 and 20 min beside the rider's best of the server's window, and the
// ride's power distribution from the ride engine, a bar per band in its zone's colour.

import SwiftUI
import ZephyrKit

struct RidePowerCard: View {
    /// The ride's own mean-max, from the engine: shown even before (or without) the server's bests.
    let rideBests: [Int: Double]
    let report: RideReport?
    let histogram: PowerHistogram?
    let ftp: Double

    static let durations = [5, 60, 300, 1_200]

    private var rows: [RideReport.Best] {
        if let bests = report?.bests.durations, !bests.isEmpty { return bests }
        return Self.durations.map { RideReport.Best(seconds: $0, ride: rideBests[$0], best: nil) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Power").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Spacing.xl) { content }
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) { content }
            }
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }

    @ViewBuilder private var content: some View {
        bestsTable.frame(minWidth: 240, alignment: .topLeading)
        if let histogram, histogram.peak > 0 {
            RidePowerDistribution(histogram: histogram, ftp: ftp)
                .frame(minWidth: 280, maxWidth: .infinity)
        }
    }

    private var bestsTable: some View {
        Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.lg, verticalSpacing: Theme.Spacing.xs) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                Text("This ride").font(.sectionLabel).foregroundStyle(Theme.textSecondary).gridColumnAlignment(.trailing)
                Text(report.map { "Your best, \($0.bests.windowDays) days" } ?? "Your best")
                    .font(.sectionLabel).foregroundStyle(Theme.textSecondary).gridColumnAlignment(.trailing)
            }
            ForEach(rows) { row in
                GridRow {
                    Text(PowerCurve.label(for: row.seconds)).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    HStack(spacing: Theme.Spacing.xs) {
                        if row.isNew, row.best != nil {
                            Image(systemName: "trophy.fill").foregroundStyle(Theme.warning).accessibilityHidden(true)
                        }
                        Text(row.ride.map { Format.watts($0) } ?? "–").font(.metricSmall).foregroundStyle(Theme.textPrimary)
                    }
                    Text(row.best.map { Format.watts($0) } ?? "–").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(PowerCurve.label(for: row.seconds)) power")
                .accessibilityValue(Self.spoken(row))
            }
        }
    }

    static func spoken(_ row: RideReport.Best) -> String {
        let ride = row.ride.map { "this ride \(Int($0.rounded())) watts" } ?? "too short this ride"
        let best = row.best.map { ", your best \(Int($0.rounded())) watts" } ?? ""
        return ride + best + (row.isNew && row.best != nil ? ", a new best" : "")
    }
}

/// The ride's seconds per power band, each bar in its zone's colour against FTP, watts along the foot.
struct RidePowerDistribution: View {
    let histogram: PowerHistogram
    let ftp: Double

    var body: some View {
        let bands = histogram.bands
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Power distribution").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            HStack(alignment: .bottom, spacing: 1) {
                ForEach(bands.indices, id: \.self) { i in
                    let band = bands[i]
                    Rectangle()
                        .fill(Theme.zone((band.watts + histogram.binWatts / 2) / max(ftp, 1)))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(1, 96 * CGFloat(band.seconds) / CGFloat(max(histogram.peak, 1))))
                        .opacity(band.seconds == 0 ? 0 : 1)
                }
            }
            .frame(height: 96, alignment: .bottom)
            HStack {
                Text("0 W")
                Spacer()
                Text(Format.watts(Double(bands.count) * histogram.binWatts))
            }
            .font(.monoCaption)
            .foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power distribution")
        .accessibilityValue(Self.spoken(histogram))
    }

    /// The band ridden longest, as VoiceOver reads the chart.
    static func spoken(_ histogram: PowerHistogram) -> String {
        guard let top = histogram.bands.max(by: { $0.seconds < $1.seconds }) else { return "" }
        let from = Int(top.watts), to = Int(top.watts + histogram.binWatts)
        return "Most time between \(from) and \(to) watts, \(Format.minutes(max(1, top.seconds / 60)))"
    }
}

extension PowerHistogram {
    /// An hour of endurance with a few hard minutes, for previews.
    static let preview = PowerHistogram(binWatts: 25, seconds: [140, 30, 40, 90, 260, 520, 880, 760, 420, 210, 160, 120, 60, 30, 20, 8, 4])
}

#Preview("Ride power") {
    VStack(spacing: Theme.Spacing.lg) {
        RidePowerCard(rideBests: [5: 812, 60: 402, 300: 301, 1_200: 262], report: .preview, histogram: .preview, ftp: 250)
        RidePowerCard(rideBests: [5: 612, 60: 302], report: nil, histogram: .preview, ftp: 250)
    }
    .padding()
    .frame(width: 820)
    .background(Theme.surface)
}
