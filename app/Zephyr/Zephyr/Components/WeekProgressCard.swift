// Components/WeekProgressCard.swift
// Zephyr
//
// This week's load done against planned, day by day, with the rider's rest days marked.

import SwiftUI
import ZephyrKit

struct WeekProgressCard: View {
    let week: TrainingWeek?
    let activities: [Activity]
    /// Days the rider doesn't train; they show a rest mark instead of an empty dot.
    var restDays: Set<Weekday> = []

    var body: some View {
        if let week {
            let done = activities.filter { week.contains($0.startDate) }.reduce(0) { $0 + ($1.tss ?? 0) }
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(alignment: .firstTextBaseline) {
                    Text("This week").font(.cardTitle).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("\(Int(done.rounded())) of \(Int(week.plannedTSS.rounded())) TSS")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
                ProgressView(value: min(done, week.plannedTSS), total: max(week.plannedTSS, 1))
                    .tint(Theme.accent)
                    .accessibilityLabel("Weekly load")
                    .accessibilityValue("\(Int(done)) of \(Int(week.plannedTSS)) TSS")
                HStack(spacing: Theme.Spacing.xs) {
                    ForEach(week.days, id: \.self) { day in
                        DayDot(day: day, sessions: week.sessions(on: day), isRestDay: restDays.contains(Weekday(date: day)))
                    }
                }
            }
            .card()
        }
    }
}

private struct DayDot: View {
    let day: Date
    let sessions: [PlannedSession]
    let isRestDay: Bool

    var body: some View {
        let isToday = Calendar.training.isDateInToday(day)
        VStack(spacing: 4) {
            Text(day.formatted(.dateTime.weekday(.narrow)))
                .font(.caption2.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Theme.accent : Theme.textSecondary)
            if isRestDay && sessions.isEmpty {
                Image(systemName: "moon.zzz")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(height: 10)
            } else {
                Circle()
                    .fill(fill)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Theme.border, lineWidth: sessions.isEmpty ? 1 : 0))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide))): \(summary)")
    }

    private var fill: Color {
        if sessions.isEmpty { return .clear }
        if sessions.allSatisfy({ $0.status == .completed }) { return Theme.success }
        if sessions.contains(where: { $0.status == .missed }) { return Theme.textSecondary.opacity(0.4) }
        return sessions.contains(where: \.isKey) ? Theme.accent : Theme.accent.opacity(0.4)
    }

    private var summary: String {
        if sessions.isEmpty { return isRestDay ? "rest day" : "nothing planned" }
        return sessions.map { "\($0.title), \($0.status.rawValue)" }.joined(separator: "; ")
    }
}

#Preview("Week progress") {
    let app = AppSession.preview()
    WeekProgressCard(week: app.training.currentWeek, activities: app.training.activities, restDays: [.monday])
        .padding()
        .background(Theme.background)
}
