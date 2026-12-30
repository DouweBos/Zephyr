// Components/PowerCurveChart.swift
// Zephyr
//
// Best power for every duration, last 90 days against all time, on a log time axis.

import Charts
import SwiftUI
import ZephyrKit

struct PowerCurveChart: View {
    let recent: [Int: Double]
    let allTime: [Int: Double]
    let estimate: CriticalPowerEstimate

    private struct Point: Identifiable {
        let series: String
        let seconds: Int
        let watts: Double
        var id: String { "\(series)-\(seconds)" }
    }

    private var points: [Point] {
        allTime.sorted { $0.key < $1.key }.map { Point(series: "All time", seconds: $0.key, watts: $0.value) }
            + recent.sorted { $0.key < $1.key }.map { Point(series: "90 days", seconds: $0.key, watts: $0.value) }
    }

    private let ticks: [Int] = [5, 60, 300, 1200, 3600]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Power curve").font(.cardTitle)
                Spacer()
                Text(estimateText).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            if let note = estimate.confidenceNote {
                Label(note, systemImage: "clock.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
            }
            if points.isEmpty {
                Text("Ride with power to see your curve.").font(.subheadline).foregroundStyle(Theme.textSecondary)
            } else {
                Chart(points) { point in
                    LineMark(x: .value("Duration", log10(Double(point.seconds))), y: .value("Watts", point.watts))
                        .foregroundStyle(by: .value("Series", point.series))
                        .interpolationMethod(.monotone)
                }
                .chartForegroundStyleScale(["90 days": Theme.accent, "All time": Theme.textSecondary.opacity(0.5)])
                .chartXAxis {
                    AxisMarks(values: ticks.map { log10(Double($0)) }) { value in
                        AxisGridLine()
                        AxisValueLabel { Text(label(for: value.as(Double.self) ?? 0)) }
                    }
                }
                .chartYAxis { AxisMarks { AxisGridLine(); AxisValueLabel() } }
                .frame(height: 200)
                .accessibilityLabel("Power curve")
                .accessibilityValue(summary)
            }
        }
        .card()
    }

    private var estimateText: String {
        switch estimate.method {
        case .criticalPower: "CP \(Int(estimate.criticalPower)) W · W′ \(Int(estimate.wPrime / 1000)) kJ"
        case .twentyMinute: "From your best 20 minutes"
        case .insufficientData: "Not enough data yet"
        }
    }

    private var summary: String {
        [60, 300, 1200].compactMap { seconds in recent[seconds].map { "\(seconds / 60) min \(Int($0)) watts" } }.joined(separator: ", ")
    }

    private func label(for value: Double) -> String {
        let seconds = Int(pow(10, value).rounded())
        return seconds < 60 ? "\(seconds)s" : seconds < 3600 ? "\(seconds / 60)m" : "\(seconds / 3600)h"
    }
}

#Preview("Power curve") {
    let training = AppSession.preview().training
    PowerCurveChart(recent: training.powerCurve90, allTime: training.powerCurveAllTime, estimate: training.estimate)
        .padding()
        .background(Theme.background)
}

#Preview("Power curve, old efforts") {
    let training = AppSession.preview().training
    // Six weeks on with no hard rides: the same curve, its confidence lowered.
    let later = {
        var aged = training.estimate
        aged.lastHardEffortDaysAgo = 45
        aged.confidence = .lowered
        return aged
    }()
    PowerCurveChart(recent: training.powerCurve90, allTime: training.powerCurveAllTime, estimate: later)
        .padding()
        .background(Theme.background)
}
