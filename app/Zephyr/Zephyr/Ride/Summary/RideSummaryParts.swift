// Ride/Summary/RideSummaryParts.swift
// Zephyr
//
// Pieces of the ride's summary: the power bests it set and the time ridden in each pacer's group.

import SwiftUI
import ZephyrKit

/// The power bests a ride set, one trophy each, beside how much they moved.
struct RideRecordsRow: View {
    let records: [PowerRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("New bests").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            HStack(spacing: Theme.Spacing.lg) {
                ForEach(records) { record in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(PowerCurve.label(for: record.seconds), systemImage: "trophy.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.warning)
                        Text(Format.watts(record.watts)).font(.metricSmall).foregroundStyle(Theme.textPrimary)
                        Text("+\(Int((record.watts - record.previous).rounded())) W").font(.monoCaption).foregroundStyle(Theme.success)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("New \(PowerCurve.label(for: record.seconds)) best")
                    .accessibilityValue("\(Int(record.watts.rounded())) watts, \(Int((record.watts - record.previous).rounded())) more")
                }
            }
        }
    }
}

#Preview("Ride new bests") {
    RideRecordsRow(records: [PowerRecord(seconds: 5, watts: 912, previous: 880), PowerRecord(seconds: 60, watts: 486, previous: 471),
                             PowerRecord(seconds: 300, watts: 334, previous: 329)])
        .padding()
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .padding()
        .background(Theme.World.sky)
}

/// How long the ride spent in each pacer's group, a minute or more: "Rode with Ansel Hart's group for 23 min".
struct RideGroupTimes: View {
    let times: [PacerGroupTime]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Riding together").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            ForEach(times, id: \.pacer) { time in
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "person.3.fill").foregroundStyle(Theme.accent).frame(width: 24).accessibilityHidden(true)
                    Text(time.pacer).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(Format.minutes(max(1, Int((time.seconds / 60).rounded())))).font(.monoCaption).foregroundStyle(Theme.textPrimary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(time.line)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

#Preview("Ride summary, with a pacer's group") {
    RideGroupTimes(times: [PacerGroupTime(pacer: "Ansel Hart", seconds: 1_380), PacerGroupTime(pacer: "Marit Dahl", seconds: 240)])
        .padding()
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .padding()
        .background(Theme.World.sky)
}
