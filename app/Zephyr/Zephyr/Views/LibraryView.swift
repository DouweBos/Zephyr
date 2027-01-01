// Views/LibraryView.swift
// Zephyr
//
// Every workout Zephyr can plan, by category, to browse or ride on its own, with the rider's own workouts first.
// One card per workout; lengths are picked in its detail. Workout files import from the toolbar or, on the Mac, dropped
// on the list.

import SwiftUI
import UniformTypeIdentifiers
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
    @State private var builder: WorkoutBuilderModel?
    @State private var importing: WorkoutImportModel?
    @State private var picksFile = false
    @State private var dropTargeted = false
    @State private var importError: String?
    @State private var readsFile = false
    @State private var section = LibrarySection.rides
    /// The workout beside the list on a wide iPad; the first until one is picked.
    @State private var picked: String?

    private var templates: [WorkoutTemplate] { WorkoutLibrary.families.filter(matches) }
    private var custom: [WorkoutTemplate] { app.isSignedIn ? app.training.customTemplates.filter(matches) : [] }

    private func matches(_ template: WorkoutTemplate) -> Bool {
        (category == nil || template.category == category)
            && (query.isEmpty || template.name.localizedCaseInsensitiveContains(query))
    }

    var body: some View {
        CatalogGate {
            switch section {
            case .rides:
                WideColumnsReader { wide in
                    if wide {
                        HStack(spacing: 0) {
                            list(wide: true).wideListColumn()
                            Divider()
                            detail
                        }
                    } else {
                        list(wide: false)
                    }
                }
            case .strength: StrengthLibraryList(section: $section, equipment: app.training.profile.equipment)
            }
        }
            .background(Theme.background)
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if readsFile {
                        ProgressView().controlSize(.small).accessibilityLabel("Reading the workout file")
                    } else {
                        Button(action: pickFile) { Label("Import workout", systemImage: "square.and.arrow.down") }
                            .accessibilityLabel("Import a workout file")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: newWorkout) { Label("New workout", systemImage: "plus") }
                }
            }
            .sheet(item: $builder) { WorkoutBuilderView(model: $0).sheetFrame(width: 620, height: 720) }
            .workoutImport($importing)
            .fileImporter(isPresented: $picksFile, allowedContentTypes: UTType.workoutFiles) { result in
                if case .success(let url) = result { importFile(url) }
            }
    }

    @ViewBuilder private var detail: some View {
        let all = custom + templates
        if let template = all.first(where: { $0.id == picked }) ?? all.first {
            WorkoutTemplateDetail(template: template).id(template.id).frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(maxWidth: .infinity)
        }
    }

    /// Pushes its detail, or on a wide iPad shows it beside the list.
    @ViewBuilder private func row(_ template: WorkoutTemplate, wide: Bool) -> some View {
        if wide {
            Button { picked = template.id } label: { TemplateRow(template: template) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked == template.id ? .isSelected : [])
        } else {
            NavigationLink { WorkoutTemplateDetail(template: template) } label: { TemplateRow(template: template) }
                .buttonStyle(.plain)
        }
    }

    private func list(wide: Bool) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.md) {
                LibrarySectionPicker(section: $section)
                ChipRow(options: [(WorkoutCategory?.none, "All")] + WorkoutCategory.allCases.map { (Optional($0), $0.title) },
                        selection: $category, label: "Category")
                if let importError {
                    Banner(symbol: "exclamationmark.triangle", message: importError, tone: .negative,
                           onDismiss: { self.importError = nil })
                }
                if !custom.isEmpty {
                    Text("YOUR WORKOUTS").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                    ForEach(custom) { row($0, wide: wide) }
                }
                Text("\(templates.count) workouts")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                ForEach(templates) { row($0, wide: wide) }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .id(app.catalog.version)
        .searchable(text: $query, prompt: "Search workouts")
        // A workout file dropped from Finder opens the same preview as Import workout.
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { WorkoutImport.Format(fileName: $0.lastPathComponent) != nil }) ?? urls.first else {
                return false
            }
            importFile(url)
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: Theme.Radius.card)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .padding(Theme.Spacing.sm)
                    .allowsHitTesting(false)
            }
        }
    }

    private func pickFile() {
        guard app.isSignedIn else { return app.showsSignIn = true }
        picksFile = true
    }

    /// The backend reads the file into the preview, or says why it can't; signed out it asks to sign in, as New workout does.
    private func importFile(_ url: URL) {
        guard app.isSignedIn else { return app.showsSignIn = true }
        readsFile = true
        Task {
            defer { readsFile = false }
            do {
                importing = WorkoutImportModel(try await app.training.importWorkout(from: url))
                importError = nil
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    /// Your own workouts are personal: signed out, the button asks you to sign in first.
    private func newWorkout() {
        guard app.isSignedIn else { return app.showsSignIn = true }
        builder = WorkoutBuilderModel()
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
        .pointerHover()
        .accessibilityElement(children: .combine)
    }

    /// A range for workouts that come in several lengths, else the one duration and its load.
    private var durations: String {
        guard !template.isCustom else {
            return "\(Format.minutes(template.durationMinutes(for: .indoor))) · \(Format.tss(template.tss(for: .indoor)))"
        }
        let lengths = WorkoutLibrary.lengths(of: template.family)
        guard let first = lengths.first, let last = lengths.last, lengths.count > 1 else {
            return "\(Format.minutes(template.durationMinutes())) · \(Format.tss(template.tss()))"
        }
        return "\(Format.minutes(first.durationMinutes()))–\(Format.minutes(last.durationMinutes()))"
    }
}

#Preview("Library") {
    LibraryView().environment(AppSession.preview())
}
