// Views/LibraryView.swift
// Zephyr
//
// Every workout Zephyr can plan, by category, to browse or ride on its own. One card per workout; lengths are picked in its detail.

import SwiftUI
import ZephyrKit

struct LibraryView: View {
    var body: some View {
        NavigationStack { LibraryContent() }
    }
}

struct LibraryContent: View {
    @Environment(AppSession.self) private var app
    @State private var category: WorkoutCategory?
    @State private var query = ""

    private var templates: [WorkoutTemplate] {
        WorkoutLibrary.families.filter { template in
            (category == nil || template.category == category)
                && (query.isEmpty || template.name.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        CatalogGate { list }
            .background(Theme.background)
            .navigationTitle("Library")
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.md) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.sm) {
                        chip(nil, title: "All")
                        ForEach(WorkoutCategory.allCases) { chip($0, title: $0.title) }
                    }
                }
                Text("\(templates.count) workouts")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                ForEach(templates) { template in
                    NavigationLink { WorkoutTemplateDetail(template: template) } label: {
                        TemplateRow(template: template)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .id(app.catalog.version)
        .searchable(text: $query, prompt: "Search workouts")
    }

    private func chip(_ value: WorkoutCategory?, title: String) -> some View {
        let selected = category == value
        return Button { category = value } label: {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, 6)
                .foregroundStyle(selected ? Theme.onAccent : Theme.textPrimary)
                .background(selected ? Theme.accent : Theme.subtleFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct TemplateRow: View {
    let template: WorkoutTemplate

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Image(systemName: template.category.symbol)
                    .foregroundStyle(Theme.category(template.category))
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(template.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(durations)
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
            WorkoutProfileView(steps: template.steps, height: 32)
        }
        .card(padding: Theme.Spacing.md)
        .accessibilityElement(children: .combine)
    }

    /// A range for workouts that come in several lengths, else the one duration and its load.
    private var durations: String {
        let lengths = WorkoutLibrary.lengths(of: template.family)
        guard let first = lengths.first, let last = lengths.last, lengths.count > 1 else {
            return "\(Format.minutes(template.durationMinutes())) · \(Format.tss(template.tss()))"
        }
        return "\(Format.minutes(first.durationMinutes()))–\(Format.minutes(last.durationMinutes()))"
    }
}

struct WorkoutTemplateDetail: View {
    @Environment(AppSession.self) private var app
    @State private var template: WorkoutTemplate

    init(template: WorkoutTemplate) {
        _template = State(initialValue: template)
    }

    private var lengths: [WorkoutTemplate] { WorkoutLibrary.lengths(of: template.family) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                Text(template.category.title.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Text(template.summary).foregroundStyle(Theme.textSecondary)
                if lengths.count > 1 {
                    Picker("Length", selection: $template) {
                        ForEach(lengths) { Text(Format.minutes($0.durationMinutes())).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
                HStack(spacing: Theme.Spacing.xl) {
                    MetricTile(label: "Outdoor", value: Format.minutes(template.durationMinutes(for: .outdoor)))
                    MetricTile(label: "Indoor", value: Format.minutes(template.durationMinutes(for: .indoor)))
                    MetricTile(label: "Load", value: Format.tss(template.tss()))
                    MetricTile(label: "IF", value: String(format: "%.2f", template.intensityFactor()))
                }
                WorkoutProfileView(steps: template.steps, height: 96).card()
                if app.isSignedIn {
                    Button { app.startRide(template: template) } label: {
                        Label("Ride it now", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    Button { app.showsSignIn = true } label: {
                        Label("Sign in to ride it", systemImage: "person.crop.circle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(template.name)
    }
}

#Preview("Library") {
    LibraryView().environment(AppSession.preview())
}

#Preview("Workout template") {
    let app = AppSession.preview()
    NavigationStack { WorkoutTemplateDetail(template: WorkoutLibrary.templates(in: .threshold)[0]) }
        .environment(app)
}

#Preview("Workout template, signed out") {
    let app = AppSession.mock(signedIn: false)
    NavigationStack { WorkoutTemplateDetail(template: WorkoutLibrary.templates(in: .threshold)[0]) }
        .environment(app)
}
