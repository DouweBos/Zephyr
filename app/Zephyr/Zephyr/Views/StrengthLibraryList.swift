// Views/StrengthLibraryList.swift
// Zephyr
//
// The Library's strength section: every session and exercise, whatever the rider's strength setting, filtered by
// equipment, length and focus, each session startable by hand.

import SwiftUI
import ZephyrKit

struct LibrarySectionPicker: View {
    @Binding var section: LibrarySection

    var body: some View {
        Picker("Library section", selection: $section) {
            ForEach(LibrarySection.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("Library section")
    }
}

struct StrengthLibraryList: View {
    @Environment(AppSession.self) private var app
    @Binding var section: LibrarySection
    @State private var mode = Mode.sessions
    @State private var filter: StrengthLibraryFilter

    enum Mode: String, CaseIterable, Identifiable {
        case sessions, exercises
        var id: String { rawValue }
        var title: String { self == .sessions ? "Sessions" : "Exercises" }
    }

    init(section: Binding<LibrarySection>, equipment: Equipment) {
        _section = section
        _filter = State(initialValue: StrengthLibraryFilter(equipment: equipment))
    }

    private var sessions: [StrengthSessionTemplate] { filter.sessions(StrengthLibrary.sessions) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.md) {
                LibrarySectionPicker(section: $section)
                Picker("Show", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Sessions or exercises")
                ChipRow(options: Equipment.allCases.map { ($0, $0.title) }, selection: $filter.equipment, label: "Equipment")
                if mode == .sessions { sessionList } else { exerciseList }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var sessionList: some View {
        ChipRow(options: StrengthLength.allCases.map { ($0, $0.title) }, selection: $filter.length, label: "Length")
        ChipRow(options: [(StrengthFocus?.none, "All")] + StrengthFocus.allCases.map { (Optional($0), $0.title) },
                selection: $filter.focus, label: "Focus")
        if sessions.isEmpty {
            EmptyStateView(systemImage: "line.3.horizontal.decrease.circle", title: "No sessions match",
                           subtitle: "Try another length or focus.", actionTitle: "Clear filters") { filter.clear() }
        } else {
            Text("\(sessions.count) sessions").font(.caption).foregroundStyle(Theme.textSecondary)
            ForEach(sessions) { session in
                NavigationLink {
                    StrengthTemplateDetail(template: session, equipment: filter.equipment)
                } label: {
                    StrengthSessionRow(session: session)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var exerciseList: some View {
        ForEach(StrengthLibraryFilter.exercisesByPattern(StrengthLibrary.exercises), id: \.pattern) { group in
            Text(group.pattern.title.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            VStack(spacing: 0) {
                ForEach(group.exercises) { exercise in
                    NavigationLink {
                        StrengthExerciseDetail(exercise: exercise, equipment: filter.equipment)
                    } label: {
                        HStack(spacing: Theme.Spacing.md) {
                            Image(systemName: exercise.pattern.symbol)
                                .foregroundStyle(Theme.info)
                                .frame(width: 28)
                                .accessibilityHidden(true)
                            Text(exercise.variant(for: filter.equipment).name)
                                .font(.rowTitle)
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .accessibilityHidden(true)
                        }
                        .padding(Theme.Spacing.md)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if exercise.id != group.exercises.last?.id { Divider().padding(.leading, 56) }
                }
            }
            .panel()
        }
    }
}

struct StrengthSessionRow: View {
    let session: StrengthSessionTemplate

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: session.focus.symbol)
                    .foregroundStyle(Theme.info)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(session.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(Format.minutes(session.durationMinutes)) · \(session.totalSets) sets")
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: Theme.Spacing.sm) {
                Text(session.focus.title).font(.caption.weight(.medium)).foregroundStyle(Theme.info)
                if session.isNovice { tag("New to lifting") }
                if session.equipment == [.none] { tag("Bodyweight") }
            }
            Text(session.summary)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: Theme.Spacing.md)
        .accessibilityElement(children: .combine)
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.subtleFill, in: Capsule())
            .foregroundStyle(Theme.textSecondary)
    }
}

#Preview("Strength library") {
    @Previewable @State var section = LibrarySection.strength
    NavigationStack { StrengthLibraryList(section: $section, equipment: .home) }
        .environment(AppSession.preview())
}
