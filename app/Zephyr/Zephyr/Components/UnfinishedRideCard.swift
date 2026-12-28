// Components/UnfinishedRideCard.swift
// Zephyr
//
// A ride the app closed on (a crash or quit), offered at the next launch: resume it, save what was ridden, or discard it.

import SwiftUI

struct UnfinishedRideCard: View {
    let summary: UnfinishedRideSummary
    let resume: () -> Void
    let save: () -> Void
    let discard: () -> Void
    @State private var confirmsDiscard = false

    private var ridden: String {
        let km = String(format: "%.1f km", summary.distanceM / 1000)
        return ([Format.clock(summary.seconds) + " ridden", km] + (summary.step.map { [$0] } ?? [])).joined(separator: " · ")
    }

    private var stopped: String {
        "Stopped " + summary.stoppedAt.formatted(.relative(presentation: .named, unitsStyle: .wide).locale(.current))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.title)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Your ride was interrupted").font(.cardTitle).foregroundStyle(Theme.textPrimary)
                    Text(summary.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Text(ridden).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    Text(stopped).font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            Text(summary.isRace
                 ? "The race rode on without you, so it can't be resumed. Save what you rode: it counts toward your training."
                 : "Pick up where you stopped: your trainer reconnects and the ride carries on, with the time away as a pause.")
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.md) { buttons }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) { buttons }
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: 460, alignment: .leading)
        .confirmationDialog("Discard this ride?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Discard ride", role: .destructive, action: discard)
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("The \(Format.clock(summary.seconds)) you rode won't be saved.")
        }
    }

    @ViewBuilder private var buttons: some View {
        if !summary.isRace {
            Button(action: resume) { Label("Resume ride", systemImage: "play.fill") }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        Button(action: save) { Label("Save what you rode", systemImage: "square.and.arrow.down") }
            .buttonStyle(.bordered)
            .modifier(DefaultIf(active: summary.isRace))
        Button("Discard", role: .destructive) { confirmsDiscard = true }
            .buttonStyle(.borderless)
            .accessibilityHint("Asks before throwing the ride away")
    }
}

/// Return presses the race's only way on, Save.
private struct DefaultIf: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if active { content.keyboardShortcut(.defaultAction) } else { content }
    }
}

#Preview("Unfinished ride") {
    UnfinishedRideCard(summary: UnfinishedRideSummary(name: "Threshold 2×20", seconds: 2292, distanceM: 18_400,
                                                      stoppedAt: .now.addingTimeInterval(-720), step: "Interval 4 of 8", isRace: false),
                       resume: {}, save: {}, discard: {})
        .background(Theme.background)
}

#Preview("Unfinished race") {
    UnfinishedRideCard(summary: UnfinishedRideSummary(name: "Harbour Crit City", seconds: 1105, distanceM: 12_000,
                                                      stoppedAt: .now.addingTimeInterval(-300), step: nil, isRace: true),
                       resume: {}, save: {}, discard: {})
        .background(Theme.background)
}
