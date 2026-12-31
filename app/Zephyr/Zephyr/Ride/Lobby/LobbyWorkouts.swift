// Ride/Lobby/LobbyWorkouts.swift
// Zephyr
//
// The lobby's workout tile: today's planned ride (or the waiting workout) first, then the catalog by time and by type,
// each workout ridden on the route that suits it best.

import SwiftUI
import ZephyrKit

struct LobbyWorkouts: View {
    @Environment(AppSession.self) private var app
    let model: LobbyModel
    @State private var browse = WorkoutBrowse(type: .endurance)

    private struct Waiting {
        let template: WorkoutTemplate
        let session: PlannedSession?
        let label: String
    }

    private var waiting: Waiting? {
        if let pending = app.zephyrRideWorkout { return Waiting(template: pending.template, session: pending.session, label: "Ride a workout") }
        return app.todaysRideToStart.map { Waiting(template: $0.template, session: $0.session, label: "Today's ride") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            if let waiting {
                featured(waiting.template, session: waiting.session, label: waiting.label)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Text("Workouts").font(.title3.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                WorkoutBrowseTiles(browse: $browse, templates: WorkoutLibrary.families)
                let shown = browse.workouts(in: WorkoutLibrary.families, excluding: waiting?.template.id)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: Theme.Spacing.sm)], spacing: Theme.Spacing.sm) {
                    ForEach(shown) { template in row(template) }
                }
                if shown.isEmpty {
                    Text("No workouts of that length and type: pick another tile.").font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .onAppear { if let waiting { browse = WorkoutBrowse(type: WorkoutType(category: waiting.template.category)) } }
    }

    private func featured(_ template: WorkoutTemplate, session: PlannedSession?, label: String) -> some View {
        let selected = model.isSelected(.workout(template, session))
        return Button { model.select(.workout(template, session)) } label: {
            HStack(spacing: Theme.Spacing.lg) {
                Image(systemName: template.category.symbol)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 72, height: 72)
                    .background(Theme.category(template.category), in: RoundedRectangle(cornerRadius: Theme.Radius.card))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(label.uppercased()).font(.sectionLabel).foregroundStyle(Theme.accent)
                    Text(template.name).font(.title3.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                    Text(Self.matchLine(template)).font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                Text(Format.indoorLength(template)).font(.metric).foregroundStyle(Theme.textPrimary)
            }
            .padding(Theme.Spacing.lg)
            .lobbySelectable(selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(template.name), \(Format.indoorLength(template))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func row(_ template: WorkoutTemplate) -> some View {
        let selected = model.isSelected(.workout(template, nil))
        return Button { model.select(.workout(template, nil)) } label: {
            HStack(spacing: Theme.Spacing.md) {
                RoundedRectangle(cornerRadius: 2).fill(Theme.category(template.category)).frame(width: 4).accessibilityHidden(true)
                Text(template.name).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Spacer(minLength: Theme.Spacing.sm)
                Text(Format.indoorLength(template)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            .padding(Theme.Spacing.md)
            .lobbySelectable(selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(template.name), \(Format.indoorLength(template))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    static func matchLine(_ template: WorkoutTemplate) -> String {
        RouteWorkout.wantsClimbs(template) ? "Matched to a route so the hard parts land on the climbs."
            : "Matched to a flat route for an even, easy ride."
    }
}

#Preview("Lobby workouts") {
    let app = AppSession.preview()
    let model = LobbyModel(app: app)
    model.pick(.workout)
    return NavigationStack { ScrollView { LobbyWorkouts(model: model).padding() } }
        .environment(app)
        .frame(width: 900, height: 700)
        .background(Theme.background)
}
