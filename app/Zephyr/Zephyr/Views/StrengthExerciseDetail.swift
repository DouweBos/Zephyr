// Views/StrengthExerciseDetail.swift
// Zephyr
//
// One exercise from the Library: its movement pattern, the gym, home and bodyweight versions, the last time it was done
// and the sessions that use it.

import SwiftUI
import ZephyrKit

struct StrengthExerciseDetail: View {
    @Environment(AppSession.self) private var app
    let exercise: Exercise
    let equipment: Equipment

    private var order: [Equipment] { [equipment] + Equipment.allCases.filter { $0 != equipment } }
    private var sessions: [StrengthSessionTemplate] {
        StrengthLibrary.sessions.filter { $0.exercises.contains { $0.exerciseID == exercise.id } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                Label(exercise.pattern.title, systemImage: exercise.pattern.symbol)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.info)
                ForEach(order) { kind in
                    let variant = exercise.variant(for: kind)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(kind.title.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                        Text(variant.name).font(.cardTitle)
                        Text(variant.cue).font(.callout).foregroundStyle(Theme.textSecondary)
                        Text(variant.isLoaded ? "With weight" : "Bodyweight")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    .accessibilityElement(children: .combine)
                }
                if app.isSignedIn, let last = app.training.lastSets(for: exercise.id) {
                    LabeledContent("Last time") {
                        Text("\(Format.lastSets(last)) · \(last.performedAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.monoCaption)
                    }
                    .card()
                }
                if !sessions.isEmpty {
                    Text("IN SESSIONS").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                    ForEach(sessions) { session in
                        NavigationLink {
                            StrengthTemplateDetail(template: session, equipment: equipment)
                        } label: {
                            StrengthSessionRow(session: session)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(exercise.variant(for: equipment).name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

#Preview("Strength exercise") {
    NavigationStack {
        StrengthExerciseDetail(exercise: StrengthLibrary.exercises[0], equipment: .gym)
    }
    .environment(AppSession.preview())
}
