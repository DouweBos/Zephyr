// Components/FitnessChart.swift
// Zephyr
//
// Fitness, fatigue and form over time, the way coaches read a performance chart.

import Charts
import SwiftUI
import ZephyrKit

struct FitnessChart: View {
    let points: [FitnessPoint]
    /// Today onward if the plan is ridden as written, drawn dashed and faded.
    var forecast: [FitnessPoint] = []
    @State private var selected: Date?

    private var ahead: [FitnessPoint] { Array(forecast.drop { day in points.last.map { day.date < $0.date } ?? false }) }

    private var selectedPoint: (point: FitnessPoint, projected: Bool)? {
        guard let selected else { return nil }
        let candidates = points.map { ($0, false) } + ahead.dropFirst().map { ($0, true) }
        return candidates.min { abs($0.0.date.timeIntervalSince(selected)) < abs($1.0.date.timeIntervalSince(selected)) }
            .map { (point: $0.0, projected: $0.1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Fitness and form").font(.cardTitle)
                Spacer()
                if let (point, projected) = selectedPoint ?? points.last.map({ (point: $0, projected: false) }) {
                    let day = point.date.formatted(.dateTime.day().month(.abbreviated))
                    Text("\(projected ? "Forecast " : "")\(day) · fitness \(Int(point.fitness)) · form \(Int(point.form))")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            chart
            .chartXSelection(value: $selected)
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
            .frame(height: 220)
            .accessibilityLabel("Fitness and form chart")
            .accessibilityValue(accessibilityValue)
            legend
        }
        .card()
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Day", point.date), y: .value("Form", point.form), series: .value("Series", "Form"))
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
            ForEach(ahead) { point in
                AreaMark(x: .value("Day", point.date), y: .value("Form", point.form), series: .value("Series", "Form forecast"))
                    .foregroundStyle(Theme.form.opacity(0.08))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Day", point.date), y: .value("Value", point.fitness), series: .value("Series", "Fitness forecast"))
                    .foregroundStyle(Theme.accent.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, dash: [5, 4]))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Day", point.date), y: .value("Value", point.fatigue), series: .value("Series", "Fatigue forecast"))
                    .foregroundStyle(Theme.fatigue.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .interpolationMethod(.monotone)
            }
            RuleMark(y: .value("Zero", 0)).foregroundStyle(Theme.border)
            if ahead.count > 1, let today = points.last {
                RuleMark(x: .value("Today", today.date))
                    .foregroundStyle(Theme.border)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            if let point = selectedPoint?.point {
                RuleMark(x: .value("Selected", point.date)).foregroundStyle(Theme.textSecondary.opacity(0.5))
            }
        }
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.lg) { legendItems }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) { legendItems }
        }
    }

    @ViewBuilder private var legendItems: some View {
        LegendDot(color: Theme.accent, label: "Fitness (42-day)")
        LegendDot(color: Theme.fatigue, label: "Fatigue (7-day)")
        LegendDot(color: Theme.form, label: "Form")
        if ahead.count > 1 { LegendDash(color: Theme.textSecondary, label: "Forecast from your plan") }
    }

    private var accessibilityValue: String {
        guard let today = points.last else { return "No data" }
        var value = "Today: fitness \(Int(today.fitness)), fatigue \(Int(today.fatigue)), form \(Int(today.form))"
        if ahead.count > 1, let end = ahead.last {
            value += ". Forecast from your plan for \(end.date.formatted(.dateTime.day().month(.wide))): fitness \(Int(end.fitness)), "
                + "fatigue \(Int(end.fatigue)), form \(Int(end.form))"
        }
        return value
    }
}

/// A dashed swatch for projected series.
struct LegendDash: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 6) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 4))
                path.addLine(to: CGPoint(x: 16, y: 4))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            .frame(width: 16, height: 8)
            .accessibilityHidden(true)
            Text(label).font(.caption).foregroundStyle(Theme.textSecondary)
        }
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
    let training = AppSession.preview().training
    FitnessChart(points: Array(training.fitnessSeries.suffix(90)), forecast: training.fitnessForecast)
        .padding()
        .background(Theme.background)
}
