// Views/StrengthTemplateDetail.swift
// Zephyr
//
// One strength session from the Library: what it works, how long, its exercises for the equipment chosen with the next
// targets, and Start session, which opens the player with nothing planned.

import SwiftUI
import ZephyrKit

struct StrengthTemplateDetail: View {
    @Environment(AppSession.self) private var app
    let template: StrengthSessionTemplate
    @State private var equipment: Equipment

    init(template: StrengthSessionTemplate, equipment: Equipment) {
        self.template = template
        _equipment = State(initialValue: equipment)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                header
                Picker("Equipment", selection: $equipment) {
                    ForEach(Equipment.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Equipment")
                StrengthPlanList(template: template, equipment: equipment, targets: targets)
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(template.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .safeAreaInset(edge: .bottom) { startBar }
    }

    /// Targets only for the equipment the backend worked them out for.
    private var targets: [String: StrengthAnswer.Target] {
        equipment == app.training.profile.equipment && app.isSignedIn ? app.training.strengthTargets(for: template) : [:]
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Label("\(template.focus.title) · \(template.phase.title)", systemImage: template.focus.symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.info)
            Text(template.summary).font(.body).foregroundStyle(Theme.textSecondary)
            HStack(spacing: Theme.Spacing.xl) {
                MetricTile(label: "Length", value: Format.minutes(template.durationMinutes))
                MetricTile(label: "Load", value: Format.tss(template.estimatedTSS))
                MetricTile(label: "Sets", value: "\(template.totalSets)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var startBar: some View {
        Group {
            if app.isSignedIn {
                Button { app.startStrength(template: template) } label: {
                    Label("Start session", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
            } else {
                Button { app.showsSignIn = true } label: {
                    Label("Sign in to start", systemImage: "person.crop.circle").frame(maxWidth: .infinity)
                }
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }
}

#Preview("Strength session template") {
    NavigationStack {
        StrengthTemplateDetail(template: StrengthLibrary.sessions[0], equipment: .home)
    }
    .environment(AppSession.preview())
}
