// Components/FitnessChart.swift
// Zephyr
//
// Fitness, fatigue and form over time, the way coaches read a performance chart.

import Charts
import SwiftUI
import ZephyrKit

struct FitnessChart: View {
    let points: [FitnessPoint]
    @State private var selected: Date?

    private var selectedPoint: FitnessPoint? {
        guard let selected else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selected)) < abs($1.date.timeIntervalSince(selected)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Fitness and form").font(.cardTitle)
                Spacer()
                if let point = selectedPoint ?? points.last {
                    Text("\(point.date.formatted(.dateTime.day().month(.abbreviated))) · fitness \(Int(point.fitness)) · form \(Int(point.form))")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Chart {
                ForEach(points) { point in
                    AreaMark(x: .value("Day", point.date), y: .value("Form", point.form))
                        .foregroundStyle(Theme.form.opacity(0.18))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Day", point.date), y: .value("Value", point.fitness), series: .value("Series", "Fitness"))
                        .foregroundStyle(Theme.accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Day", point.date), y: .value("Value", point.fatigue), series: .value("Series", "Fatigue"))
                        .foregroundStyle(Theme.fatigue)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                        .interpolationMethod(.monotone)
                }
                RuleMark(y: .value("Zero", 0)).foregroundStyle(Theme.border)
                if let point = selectedPoint {
                    RuleMark(x: .value("Selected", point.date)).foregroundStyle(Theme.textSecondary.opacity(0.5))
                }
            }
            .chartXSelection(value: $selected)
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
            .frame(height: 220)
            .accessibilityLabel("Fitness and form chart")
            .accessibilityValue(points.last.map { "Fitness \(Int($0.fitness)), fatigue \(Int($0.fatigue)), form \(Int($0.form))" } ?? "No data")
            HStack(spacing: Theme.Spacing.lg) {
                LegendDot(color: Theme.accent, label: "Fitness (42-day)")
                LegendDot(color: Theme.fatigue, label: "Fatigue (7-day)")
                LegendDot(color: Theme.form, label: "Form")
            }
        }
        .card()
    }
}

struct LegendDot: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.caption).foregroundStyle(Theme.textSecondary)
        }
    }
}

#Preview("Fitness chart") {
    FitnessChart(points: AppSession.preview().training.fitnessSeries)
        .padding()
        .background(Theme.background)
}
