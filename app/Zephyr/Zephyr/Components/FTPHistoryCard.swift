// Components/FTPHistoryCard.swift
// Zephyr
//
// eFTP by week, and where it might be in four weeks if the plan is ridden, labelled as a prediction.

import Charts
import SwiftUI
import ZephyrKit

struct FTPHistoryCard: View {
    let history: [(Date, Double)]
    let current: Double
    let isOverride: Bool
    var prediction: FTPPrediction?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("eFTP").font(.cardTitle)
                Spacer()
                Text("\(Int(current.rounded())) W\(isOverride ? " (set by you)" : "")").font(.metricSmall)
            }
            chart
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 140)
                .accessibilityLabel("Estimated FTP by week")
            predictionRow
            Text("Estimated from your best efforts between 3 and 20 minutes over the last 90 days.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private var chart: some View {
        Chart {
            ForEach(history, id: \.0) { date, watts in
                LineMark(x: .value("Week", date), y: .value("eFTP", watts), series: .value("Series", "eFTP"))
                    .foregroundStyle(Theme.accent)
                    .interpolationMethod(.stepEnd)
                PointMark(x: .value("Week", date), y: .value("eFTP", watts))
                    .foregroundStyle(Theme.accent)
                    .symbolSize(18)
            }
            if let prediction, let start = history.last?.0 {
                // A wedge from today's FTP to the predicted range.
                ForEach([(start, current, current), (prediction.date, prediction.low, prediction.high)], id: \.0) { date, low, high in
                    AreaMark(x: .value("Week", date), yStart: .value("Low", low), yEnd: .value("High", high),
                             series: .value("Series", "Prediction"))
                        .foregroundStyle(Theme.accent.opacity(0.15))
                }
                RuleMark(x: .value("Week", prediction.date), yStart: .value("Low", prediction.low), yEnd: .value("High", prediction.high))
                    .foregroundStyle(Theme.accent.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [3, 3]))
            }
        }
    }

    @ViewBuilder private var predictionRow: some View {
        if let prediction {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Prediction for \(prediction.date.formatted(.dateTime.day().month(.abbreviated)))",
                          systemImage: "chart.line.uptrend.xyaxis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text("\(Int(prediction.low))–\(Int(prediction.high)) W")
                        .font(.metricSmall)
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(explanation(prediction))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Predicted FTP on \(prediction.date.formatted(.dateTime.day().month(.wide))) if you follow the plan")
            .accessibilityValue("\(Int(prediction.low)) to \(Int(prediction.high)) watts. \(explanation(prediction))")
        } else {
            Text("No prediction yet: it needs six weeks of rides with power and two weeks of plan ahead.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private func explanation(_ prediction: FTPPrediction) -> String {
        let response = prediction.basis == .yourTrend ? "how your eFTP has followed your fitness" : "a typical response"
        let change = Int(prediction.fitnessChange.rounded())
        return "If you ride the plan, fitness moves \(change >= 0 ? "+" : "")\(change). The range comes from that and \(response); "
            + "riders respond very differently, so treat it as a rough guide. Zones and the plan keep using today's FTP."
    }
}

#Preview("eFTP") {
    let training = AppSession.preview().training
    FTPHistoryCard(history: training.ftpHistory(), current: training.ftp, isOverride: false, prediction: training.ftpPrediction)
        .padding()
        .background(Theme.background)
}
