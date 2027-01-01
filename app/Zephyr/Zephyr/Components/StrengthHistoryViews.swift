// Components/StrengthHistoryViews.swift
// Zephyr
//
// Strength in the history: a logged session's sets in its detail, and Progress's card of the recent sessions.

import SwiftUI
import ZephyrKit

/// Each exercise of a logged session with its sets as done, swaps and skips named.
struct StrengthSetsCard: View {
    let log: StrengthLog
    let equipment: Equipment

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Sets").font(.cardTitle)
            ForEach(log.exercises) { entry in
                row(entry)
            }
            Divider()
            Text(summary).font(.monoCaption).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var summary: String {
        let volume = log.totalVolumeKg
        return "\(log.completedSets) \(log.completedSets == 1 ? "set" : "sets") done" + (volume > 0 ? " · \(Format.kg(volume.rounded())) volume" : "")
    }

    private func name(_ id: String) -> String {
        StrengthLibrary.exercise(id: id)?.variant(for: log.equipment ?? equipment).name ?? id
    }

    /// Logs from before `isTimed` was recorded read it from the session's prescription.
    private func isTimed(_ entry: ExerciseLog) -> Bool {
        entry.isTimed ?? StrengthLibrary.session(id: log.templateID)?.exercises
            .first { $0.exerciseID == (entry.replaces ?? entry.exerciseID) }?.isTimed ?? false
    }

    private func row(_ entry: ExerciseLog) -> some View {
        let skipped = entry.skipped == true
        let done = entry.sets.filter(\.completed)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(name(entry.exerciseID)).font(.rowTitle).strikethrough(skipped)
                if let replaced = entry.replaces {
                    Text("for \(name(replaced))").font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            if skipped || done.isEmpty {
                Text(skipped ? "Skipped" : "Not done").font(.caption).foregroundStyle(Theme.textSecondary)
            } else {
                Text(done.map { Format.strengthSet(reps: $0.reps, weightKg: $0.weightKg, isTimed: isTimed(entry)) }
                    .joined(separator: ", "))
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Sessions in the last 28 days and the latest three, from the backend's strength answer.
struct StrengthProgressCard: View {
    let answer: StrengthAnswer

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Strength").font(.cardTitle)
                Spacer()
                Text("\(answer.last28Days) in 28 days").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            ForEach(answer.recent.prefix(3)) { session in
                NavigationLink { ActivityDetailView(activityID: session.activityId) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                            Text(session.performedAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Text(detail(session)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }

    private func detail(_ session: StrengthAnswer.SessionBrief) -> String {
        var parts = ["\(session.completedSets) \(session.completedSets == 1 ? "set" : "sets")"]
        if session.volumeKg > 0 { parts.append(Format.kg(session.volumeKg.rounded())) }
        parts.append(Format.tss(session.tss))
        return parts.joined(separator: " · ")
    }
}

#Preview("Strength sets") {
    let log = StrengthLog(templateID: "str-foundation-a", performedAt: .now, durationMinutes: 44, exercises: [
        ExerciseLog(exerciseID: "squat", sets: [SetLog(reps: 6, weightKg: 60), SetLog(reps: 6, weightKg: 60)]),
        ExerciseLog(exerciseID: "bench-press", sets: [], skipped: true),
        ExerciseLog(exerciseID: "pulldown", sets: [SetLog(reps: 8, weightKg: 40)], replaces: "row"),
        ExerciseLog(exerciseID: "plank", sets: [SetLog(reps: 45, weightKg: 0)], isTimed: true)
    ], equipment: .gym)
    ScrollView { StrengthSetsCard(log: log, equipment: .gym).padding() }
        .background(Theme.background)
        .environment(AppSession.preview())
}
