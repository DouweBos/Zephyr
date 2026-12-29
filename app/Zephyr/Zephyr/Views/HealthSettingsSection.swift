// Views/HealthSettingsSection.swift
// Zephyr
//
// Settings' Health section: the iPhone's opt-in and what each marker says; the Mac shows what the iPhone synced.

import SwiftUI
import ZephyrKit

struct HealthSettingsSection: View {
    @Environment(AppSession.self) private var app

    private var health: HealthStore { app.health }

    var body: some View {
        Section {
            if health.isAvailable { optIn } else { synced }
        } header: {
            Text("Health")
        } footer: {
            if health.isAvailable { Text(Self.explanation) }
        }
    }

    static let explanation = "Zephyr reads HRV, resting heart rate and sleep from Health, whichever watch or ring wrote "
        + "them, and compares each with your own normal over the past month. Low HRV, a raised resting heart rate "
        + "or short sleep lower readiness a little; how you feel still counts most. Readings stay on your iPhone: only "
        + "a daily summary syncs, so your Mac scores the day the same way."

    @ViewBuilder private var optIn: some View {
        Toggle("Use Health in readiness", isOn: Binding(get: { health.isEnabled },
                                                       set: { on in Task { await health.setEnabled(on) } }))
        if health.isEnabled {
            ForEach(HealthMarker.Kind.allCases) { kind in
                row(kind) { status(health.readings[kind]) }
            }
            if health.hrvSources.count > 1 { hrvSourcePicker }
            if !health.isLoading, !health.readings.isEmpty, health.readings.values.allSatisfy({ $0 == .noData }) {
                Text("Nothing from Health yet. If you didn't allow Zephyr, turn it on in the Health app under Sharing, Apps.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        if let error = health.error {
            Text(error).font(.caption).foregroundStyle(Theme.danger)
        }
    }

    @ViewBuilder private var synced: some View {
        let markers = app.training.todaysHealth
        if markers.isEmpty {
            Text("Turn on Health in Zephyr on your iPhone, and its HRV, resting heart rate and sleep count in readiness here too.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        } else {
            ForEach(markers) { marker in
                row(marker.kind) { status(.ready(marker)) }
            }
            Text("From Zephyr on your iPhone").font(.caption).foregroundStyle(Theme.textSecondary)
        }
    }

    // Watches and rings disagree on HRV, so its baseline keeps to one; the latest unless the rider picks.
    private var hrvSourcePicker: some View {
        Picker("HRV from", selection: Binding(get: { health.hrvSource }, set: { health.pickHRVSource($0) })) {
            Text("Latest, \(health.hrvSources[0])").tag(String?.none)
            ForEach(health.hrvSources, id: \.self) { Text($0).tag(String?.some($0)) }
        }
    }

    private func row(_ kind: HealthMarker.Kind, @ViewBuilder value: () -> some View) -> some View {
        LabeledContent {
            value()
        } label: {
            Label(kind.title, systemImage: Self.symbol(kind))
        }
    }

    @ViewBuilder private func status(_ reading: HealthBaseline.Reading?) -> some View {
        switch reading {
        case nil:
            if health.isLoading { ProgressView().controlSize(.small) } else { Text("Not read yet") }
        case .noData?:
            Text("No data")
        case let .learning(days)?:
            Text("Learning your normal, \(days) of \(HealthBaseline.recentDays + HealthBaseline.minimumBaselineDays) days")
        case .notRecent?:
            Text("Nothing this week")
        case let .ready(marker)?:
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(marker.kind.format(marker.value)), \(marker.statusText)")
                    .font(.monoCaption)
                    .foregroundStyle(marker.isStrain ? Theme.warning : Theme.textPrimary)
                Text(Self.caption(marker)).font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// The normal range, and sleep's stages when the source records them.
    static func caption(_ marker: HealthMarker) -> String {
        var parts = ["normal \(marker.kind.range(marker.normalLow, marker.normalHigh))"]
        if let source = marker.source { parts.append(source) }
        if let nights = marker.shortNights, nights > 1 { parts.append("\(nights) short nights") }
        if let deep = marker.deep { parts.append("deep \(HealthMarker.Kind.sleep.format(deep))") }
        if let rem = marker.rem { parts.append("REM \(HealthMarker.Kind.sleep.format(rem))") }
        return parts.joined(separator: " · ")
    }

    static func symbol(_ kind: HealthMarker.Kind) -> String {
        switch kind {
        case .hrv: "waveform.path.ecg"
        case .restingHeartRate: "heart"
        case .sleep: "bed.double"
        }
    }
}

/// Settings' Health section on its own page, where the readiness card links to it on iPhone.
struct HealthSettingsPage: View {
    var body: some View {
        Form { HealthSettingsSection() }
            .formStyle(.grouped)
            .navigationTitle("Health")
    }
}

#Preview("Health settings") {
    let app = AppSession.preview()
    Form { HealthSettingsSection() }
        .formStyle(.grouped)
        .environment(app)
        .task { await app.health.setEnabled(true) }
}

#Preview("Health settings, off") {
    Form { HealthSettingsSection() }
        .formStyle(.grouped)
        .environment(AppSession.preview())
}
