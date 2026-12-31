// Ride/Summary/RideWeekFormCard.swift
// Zephyr
//
// The summary's plan side, from the server's report: this week's time and load against the plan with the ride's
// part, the on-plan streak, and how the ride moved fitness, fatigue and form.

import SwiftUI
import ZephyrKit

struct RideWeekFormCard: View {
    let state: RideReportState

    var body: some View {
        switch state {
        case .ready(let report):
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Spacing.xl) { parts(report) }
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) { parts(report) }
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        case .loading:
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .fill(Theme.subtleFill)
                .frame(height: 150)
                .overlay { ProgressView().controlSize(.small) }
                .accessibilityLabel("Loading your week and form")
        case .unavailable:
            Label("Your week, form and bests show when Zephyr's server can be reached.", systemImage: "icloud.slash")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    @ViewBuilder private func parts(_ report: RideReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("This week").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            if let week = report.week {
                RideWeekBar(label: "Time", done: week.doneMinutes, ride: week.rideMinutes, planned: week.plannedMinutes,
                            format: { Format.minutes(Int($0.rounded())) })
                RideWeekBar(label: "Load", done: week.doneTSS, ride: week.rideTSS, planned: week.plannedTSS,
                            format: { "\(Int($0.rounded()))" }, unit: " TSS")
                Text("This ride: +\(Format.minutes(Int(week.rideMinutes.rounded()))), +\(Format.tss(week.rideTSS))")
                    .font(.monoCaption).foregroundStyle(Theme.accent)
            }
            RideStreakLine(streak: report.streak)
        }
        .frame(minWidth: 260, maxWidth: .infinity, alignment: .leading)
        RideFormChange(change: report.form)
            .frame(minWidth: 220, maxWidth: .infinity, alignment: .leading)
    }
}

/// One of the week's bars: the rest of the week before this ride in a quiet fill, the ride's part in the accent.
struct RideWeekBar: View {
    let label: String
    let done: Double
    let ride: Double
    let planned: Double
    let format: (Double) -> String
    var unit = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                Text(label).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("\(format(done)) of \(format(planned))\(unit)").font(.monoCaption).foregroundStyle(Theme.textPrimary)
            }
            GeometryReader { geo in
                let scale = geo.size.width / max(planned, done, 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.subtleFill)
                    Capsule().fill(Theme.accent.opacity(0.35)).frame(width: max(0, done) * scale)
                    Capsule().fill(Theme.accent)
                        .frame(width: max(0, min(ride, done)) * scale)
                        .offset(x: max(0, done - ride) * scale)
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) this week")
        .accessibilityValue("\(format(done)) of \(format(planned))\(unit), this ride \(format(ride))\(unit)")
    }
}

/// Weeks in a row on plan, or how far this week has to go before it counts.
struct RideStreakLine: View {
    let streak: RideReport.Streak

    private var text: String {
        let weeks = streak.weeks == 1 ? "1 week" : "\(streak.weeks) weeks"
        if streak.thisWeekCounts { return "\(weeks) on plan" }
        let share = "This week is \(Int((streak.share * 100).rounded()))% of its load: 75% keeps the streak"
        return streak.weeks > 0 ? "\(weeks) on plan. \(share)" : share
    }

    var body: some View {
        Label(text, systemImage: streak.thisWeekCounts ? "flame.fill" : "flame")
            .font(.subheadline)
            .foregroundStyle(streak.thisWeekCounts ? Theme.success : Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// "Fresh → Productive": the form the ride started in and the one tomorrow starts with, and what it added.
struct RideFormChange: View {
    let change: RideReport.FormChange

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Form").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                state(change.before, caption: "Today")
                Image(systemName: "arrow.right").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                state(change.after, caption: "Tomorrow")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Form")
            .accessibilityValue("\(change.before.state.title) today, \(change.after.state.title) tomorrow")
            ViewThatFits {
                HStack(spacing: Theme.Spacing.lg) { deltas }
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) { deltas }
            }
        }
    }

    private func state(_ form: RideReport.Form, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(form.state.title).font(.metric).foregroundStyle(form.state.color)
            Text("\(caption) \(Self.signed(form.form))").font(.monoCaption).foregroundStyle(Theme.textSecondary)
        }
    }

    @ViewBuilder private var deltas: some View {
        delta("Fitness", change.after.fitness, change.after.fitness - change.before.fitness, Theme.accent)
        delta("Fatigue", change.after.fatigue, change.after.fatigue - change.before.fatigue, Theme.fatigue)
    }

    private func delta(_ label: String, _ value: Double, _ change: Double, _ color: Color) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(label).font(.caption).foregroundStyle(Theme.textSecondary)
            Text("\(Int(value.rounded()))").font(.metricSmall).foregroundStyle(color)
            Text(String(format: "%+.1f", change)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(value.rounded())), up \(String(format: "%.1f", change)) from this ride")
    }

    static func signed(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded > 0 ? "+\(rounded)" : "\(rounded)"
    }
}

extension RideReport {
    /// A fresh rider part-way through a build week after a solid ride, for previews.
    static let preview = RideReport(
        week: .init(start: .now, plannedMinutes: 300, doneMinutes: 190, plannedTSS: 300, doneTSS: 230, rideMinutes: 62, rideTSS: 88),
        streak: .init(weeks: 3, thisWeekCounts: true, share: 0.77),
        form: .init(before: .init(fitness: 50, fatigue: 44, form: 7), after: .init(fitness: 52.1, fatigue: 56.6, form: -4.5)),
        bests: .init(windowDays: 90, durations: [.init(seconds: 5, ride: 812, best: 790), .init(seconds: 60, ride: 402, best: 431),
                                                 .init(seconds: 300, ride: 301, best: 318), .init(seconds: 1_200, ride: 262, best: 270)]))
}

#Preview("Ride week and form") {
    VStack(spacing: Theme.Spacing.lg) {
        RideWeekFormCard(state: .ready(.preview))
        RideWeekFormCard(state: .ready(RideReport(week: nil, streak: .init(weeks: 0, thisWeekCounts: false, share: 0.4),
                                                  form: RideReport.preview.form, bests: RideReport.preview.bests)))
        RideWeekFormCard(state: .loading)
        RideWeekFormCard(state: .unavailable)
    }
    .padding()
    .frame(width: 820)
    .background(Theme.surface)
}
