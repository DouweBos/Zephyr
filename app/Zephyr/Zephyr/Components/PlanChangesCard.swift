// Components/PlanChangesCard.swift
// Zephyr
//
// What a reshaped plan changed in the next two weeks, day by day, and where the planner's rules held a nudge back.

import SwiftUI
import ZephyrKit

struct PlanChangesCard: View {
    let changes: [PlanDayChange]
    let notes: [String]
    /// Opens the day's session; nil keeps the days plain text.
    var onOpen: ((String) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("What changed").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            if changes.isEmpty {
                Text("Nothing in the next two weeks changed.")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(changes) { change in
                if let id = change.sessionID, let onOpen {
                    Button { onOpen(id) } label: { row(change, opens: true) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the session")
                } else {
                    row(change, opens: false)
                }
            }
            if !notes.isEmpty {
                Divider()
                Text("Held back by the plan's rules").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                ForEach(notes, id: \.self) { note in
                    Label(note, systemImage: "shield.lefthalf.filled")
                        .font(.callout)
                        .foregroundStyle(Theme.textPrimary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func row(_ change: PlanDayChange, opens: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.md) {
            Text(change.date.formatted(.dateTime.weekday(.abbreviated).day()))
                .font(.monoCaption)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 56, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(change.before.isEmpty ? "Rest" : change.before.joined(separator: ", "))
                    .font(.footnote)
                    .strikethrough()
                    .foregroundStyle(Theme.textSecondary)
                Text(change.after.isEmpty ? "Rest" : change.after.joined(separator: ", "))
                    .font(.callout)
                    .foregroundStyle(Theme.textPrimary)
            }
            Spacer(minLength: 0)
            if opens {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility(change))
    }

    private func accessibility(_ change: PlanDayChange) -> String {
        let before = change.before.isEmpty ? "rest" : change.before.joined(separator: ", ")
        let after = change.after.isEmpty ? "rest" : change.after.joined(separator: ", ")
        return "\(change.date.formatted(.dateTime.weekday(.wide).day())): \(before), now \(after)"
    }
}

#Preview("Plan changes") {
    let day = Calendar.training.startOfDay(for: .now)
    ScrollView {
        PlanChangesCard(
            changes: [
                PlanDayChange(date: day, before: ["VO2max 5×4"], after: ["Threshold 3×12"], sessionID: "a"),
                PlanDayChange(date: day.addingTimeInterval(2 * 86_400), before: ["Endurance 90"], after: ["Endurance 75"], sessionID: "b"),
                PlanDayChange(date: day.addingTimeInterval(3 * 86_400), before: ["Endurance 60"], after: [])
            ],
            notes: ["Kept some VO2max: a block mixes at least two kinds of hard session."], onOpen: { _ in })
            .padding()
    }
    .background(Theme.background)
}
