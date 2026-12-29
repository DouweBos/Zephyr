// Components/ActivityStreamCharts.swift
// Zephyr
//
// An activity's streams as charts (power, heart rate, cadence, speed, elevation), its laps, and its route on a map.

import Charts
import MapKit
import SwiftUI
import ZephyrKit

/// One stream over the ride, with its average and highest value.
struct ActivityStreamChart: View {
    let kind: ActivitySeries.Kind
    let streams: ActivityStreams

    private var color: Color {
        switch kind {
        case .power: Theme.accent
        case .heartRate: Theme.danger
        case .cadence: Theme.info
        case .speed: Theme.form
        case .elevation: Theme.textSecondary
        }
    }

    var body: some View {
        let points = ActivitySeries.points(kind, in: streams)
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(kind.title).font(.cardTitle)
                Spacer()
                if let summary = ActivitySeries.summary(kind, in: streams) {
                    Text("avg \(value(summary.average)) · max \(value(summary.max)) \(kind.unit)")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Chart(points, id: \.second) { point in
                if kind == .elevation {
                    AreaMark(x: .value("Time", point.second), y: .value(kind.title, point.value))
                        .foregroundStyle(color.opacity(0.3))
                }
                LineMark(x: .value("Time", point.second), y: .value(kind.title, point.value))
                    .foregroundStyle(color)
                    .interpolationMethod(.monotone)
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { mark in
                    AxisGridLine()
                    AxisValueLabel { if let second = mark.as(Int.self) { Text(Format.clock(second)) } }
                }
            }
            .chartYScale(domain: .automatic(includesZero: kind != .elevation && kind != .heartRate))
            .frame(height: 120)
            .accessibilityLabel("\(kind.title) over the ride")
        }
        .card()
    }

    private func value(_ value: Double) -> String {
        kind == .speed ? value.formatted(.number.precision(.fractionLength(1))) : "\(Int(value.rounded()))"
    }
}

/// The activity's laps: length, average power and heart rate.
struct ActivityLapsCard: View {
    let laps: [Lap]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Laps").font(.cardTitle)
            ForEach(Array(laps.enumerated()), id: \.offset) { index, lap in
                HStack {
                    Text("\(index + 1)").font(.monoCaption).foregroundStyle(Theme.textSecondary).frame(width: 24, alignment: .leading)
                    Text(Format.clock(lap.durationSec)).font(.monoCaption)
                    Spacer()
                    if let power = lap.avgPower { Text(Format.watts(power)).font(.monoCaption) }
                    if let hr = lap.avgHeartRate {
                        Text("\(Int(hr)) bpm").font(.monoCaption).foregroundStyle(Theme.textSecondary).frame(minWidth: 64, alignment: .trailing)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

/// The GPS track on a map.
struct ActivityRouteMap: View {
    let latlng: [[Double]]

    private var coordinates: [CLLocationCoordinate2D] {
        latlng.filter { $0.count == 2 }.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
    }

    var body: some View {
        Map(interactionModes: [.pan, .zoom]) {
            MapPolyline(coordinates: coordinates).stroke(Theme.accent, lineWidth: 3)
        }
        .frame(height: 240)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityLabel("Map of the ride")
    }
}

#Preview("Activity stream charts") {
    let app = AppSession.preview()
    ScrollView {
        VStack {
            if let streams = app.training.activities.last(where: { $0.streams?.power != nil })?.streams {
                ForEach(ActivitySeries.kinds(in: streams), id: \.self) { ActivityStreamChart(kind: $0, streams: streams) }
            }
            ActivityLapsCard(laps: [Lap(startSec: 0, durationSec: 600, avgPower: 180, avgHeartRate: 130),
                                    Lap(startSec: 600, durationSec: 1200, avgPower: 260, avgHeartRate: 158)])
        }
        .padding()
    }
    .background(Theme.background)
}
