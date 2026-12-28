// Components/RideTraceChart.swift
// Zephyr
//
// A ride as it went: power and heart rate over time, on the road's elevation drawn behind them, from the ride's
// one-a-second streams averaged into a few hundred points.

import Charts
import SwiftUI
import ZephyrKit

struct RideTraceChart: View {
    let streams: ActivityStreams
    var height: CGFloat = 140

    struct Point: Identifiable {
        let second: Int
        let power: Double?
        let heartRate: Double?
        let altitude: Double?
        var id: Int { second }
    }

    /// The streams averaged over equal spans, at most `buckets` of them; a stream that's all zeros (no strap) is left out.
    static func points(_ streams: ActivityStreams, buckets: Int = 240) -> [Point] {
        let count = streams.time.count
        guard count > 1 else { return [] }
        func usable(_ values: [Double]?) -> [Double]? { values.flatMap { $0.contains { $0 > 0 } ? $0 : nil } }
        let power = usable(streams.power), heart = usable(streams.heartRate), altitude = streams.altitude
        let span = max(1, Int((Double(count) / Double(buckets)).rounded(.up)))
        func mean(_ values: [Double]?, _ range: Range<Int>, skipZeros: Bool = false) -> Double? {
            guard let values, range.lowerBound < values.count else { return nil }
            let slice = values[range.clamped(to: 0..<values.count)].filter { !skipZeros || $0 > 0 }
            return slice.isEmpty ? nil : slice.reduce(0, +) / Double(slice.count)
        }
        return stride(from: 0, to: count, by: span).map { start in
            let range = start..<min(count, start + span)
            return Point(second: streams.time[start], power: mean(power, range), heartRate: mean(heart, range, skipZeros: true),
                         altitude: mean(altitude, range))
        }
    }

    var body: some View {
        let points = Self.points(streams)
        let top = max(100, points.compactMap { max($0.power ?? 0, $0.heartRate ?? 0) }.max() ?? 100)
        let heights = points.compactMap(\.altitude)
        let low = heights.min() ?? 0, rise = max(10, (heights.max() ?? 0) - low)
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.md) {
                legend("Power", Theme.accent)
                if points.contains(where: { $0.heartRate != nil }) { legend("Heart rate", Theme.danger) }
                if !heights.isEmpty { legend("Elevation", Theme.textSecondary) }
            }
            Chart {
                // Elevation behind, scaled into the lower two thirds so the lines stay readable over it.
                ForEach(points.filter { $0.altitude != nil }) { point in
                    AreaMark(x: .value("Time", point.second), y: .value("Elevation", ((point.altitude ?? low) - low) / rise * top * 0.66))
                        .foregroundStyle(Theme.textSecondary.opacity(0.22))
                        .interpolationMethod(.monotone)
                }
                ForEach(points.filter { $0.power != nil }) { point in
                    LineMark(x: .value("Time", point.second), y: .value("Watts", point.power ?? 0), series: .value("Stream", "Power"))
                        .foregroundStyle(Theme.accent)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                ForEach(points.filter { $0.heartRate != nil }) { point in
                    LineMark(x: .value("Time", point.second), y: .value("bpm", point.heartRate ?? 0), series: .value("Stream", "Heart rate"))
                        .foregroundStyle(Theme.danger)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine()
                    AxisValueLabel { Text(Format.clock(value.as(Int.self) ?? 0)) }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) { AxisGridLine(); AxisValueLabel() } }
            .chartYScale(domain: 0...top * 1.05)
            .frame(height: height)
            .accessibilityLabel("Power, heart rate and elevation over the ride")
            .accessibilityValue(summary(points))
        }
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).font(.caption).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityHidden(true)
    }

    private func summary(_ points: [Point]) -> String {
        let watts = points.compactMap(\.power), beats = points.compactMap(\.heartRate)
        var parts: [String] = []
        if let peak = watts.max() { parts.append("power up to \(Int(peak.rounded())) watts") }
        if let peak = beats.max() { parts.append("heart rate up to \(Int(peak.rounded())) bpm") }
        return parts.joined(separator: ", ")
    }
}

#Preview("Ride trace") {
    let seconds = Array(0..<2400)
    let streams = ActivityStreams(time: seconds, power: seconds.map { 190 + 90 * sin(Double($0) / 300) },
                                  heartRate: seconds.map { 120 + 30 * sin(Double($0) / 300 - 0.4) },
                                  altitude: seconds.map { 20 + 180 * max(0, sin(Double($0) / 800)) })
    RideTraceChart(streams: streams)
        .padding()
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .padding()
        .background(Theme.World.sky)
}
