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

    private var synced: some View {
        SyncedHealthRows(synced: SyncedHealth(profile: app.training.profile, today: app.training.now()), today: app.training.now())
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

/// The Mac's Health rows: each marker the iPhone synced, with its week, and when it last came.
struct SyncedHealthRows: View {
    let synced: SyncedHealth
    let today: Date

    var body: some View {
        if synced.isEmpty {
            Text("Turn on Health in Zephyr on your iPhone, and its HRV, resting heart rate and sleep count in readiness here too.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        } else {
            ForEach(synced.weeks) { week in
                LabeledContent {
                    SyncedMarkerWeek(week: week, today: today)
                } label: {
                    Label(week.kind.title, systemImage: HealthSettingsSection.symbol(week.kind))
                }
            }
            Text(Self.line(synced, today: today))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    /// "From Zephyr on your iPhone, today"; once it's behind, how to bring it up to date.
    static func line(_ synced: SyncedHealth, today: Date) -> String {
        guard let last = synced.lastSynced else { return "" }
        if synced.isCurrent(today: today) { return "From Zephyr on your iPhone, today. Readiness here scores the same day the same way." }
        let when = day(last, today: today)
        return "From Zephyr on your iPhone, last synced \(when == "Yesterday" ? "yesterday" : when). Open Zephyr on your iPhone "
            + "to bring today's in; until then readiness here leaves Health out."
    }

    /// "Yesterday", or the weekday for the rest of the week.
    static func day(_ date: Date, today: Date) -> String {
        let calendar = Calendar.training
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return Format.relativeDay(date, now: today)
    }
}

/// One marker as the iPhone synced it: today's value and normal (or the last day it came), and a dot a day for the week.
struct SyncedMarkerWeek: View {
    let week: SyncedHealth.Week
    let today: Date

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let latest = week.latest {
                let isToday = Calendar.training.isDate(latest.day, inSameDayAs: today)
                Text("\(latest.marker.kind.format(latest.marker.value)), \(latest.marker.statusText)")
                    .font(.monoCaption)
                    .foregroundStyle(latest.marker.isStrain && isToday ? Theme.warning : isToday ? Theme.textPrimary : Theme.textSecondary)
                Text((isToday ? "" : "\(SyncedHealthRows.day(latest.day, today: today)) · ") + HealthSettingsSection.caption(latest.marker))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("Nothing this week").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 3) {
                ForEach(Array(week.days.enumerated()), id: \.offset) { _, day in
                    Circle()
                        .strokeBorder(day.marker == nil ? Theme.textSecondary.opacity(0.5) : .clear, lineWidth: 1)
                        .background(Circle().fill(Self.fill(day.marker)))
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Self.weekLabel(week))
        }
    }

    private static func fill(_ marker: HealthMarker?) -> Color {
        guard let marker else { return .clear }
        return marker.isStrain ? Theme.warning : Theme.textSecondary
    }

    /// "Last 7 days: 2 of 6 synced days off normal".
    static func weekLabel(_ week: SyncedHealth.Week) -> String {
        "Last \(SyncedHealth.days) days: \(week.syncedDays) synced, \(week.strainDays) on the strained side of normal"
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

#Preview("Health settings, synced from the iPhone") {
    var profile = AthleteProfile()
    profile.health = HealthSyncedPreview.week(today: .now)
    var behind = AthleteProfile()
    behind.health = HealthSyncedPreview.week(today: .now, skipToday: true)
    return Form {
        Section("Health") { SyncedHealthRows(synced: SyncedHealth(profile: profile, today: .now), today: .now) }
        Section("Behind") { SyncedHealthRows(synced: SyncedHealth(profile: behind, today: .now), today: .now) }
    }
    .formStyle(.grouped)
}

#Preview("Health settings, off") {
    Form { HealthSettingsSection() }
        .formStyle(.grouped)
        .environment(AppSession.preview())
}

/// A week of synced markers, HRV dipping over the last four mornings, for previews and tests.
enum HealthSyncedPreview {
    static func week(today: Date, skipToday: Bool = false) -> [String: [HealthMarker]] {
        var health: [String: [HealthMarker]] = [:]
        for back in (skipToday ? 1 : 0)..<7 {
            guard let day = Calendar.training.date(byAdding: .day, value: -back, to: today) else { continue }
            let low = back < 4
            health[ISO8601.day(day)] = [
                HealthMarker(kind: .hrv, value: low ? 46 : 58, normalLow: 52, normalHigh: 64, status: low ? .low : .normal, source: "Apple Watch"),
                HealthMarker(kind: .restingHeartRate, value: 50, normalLow: 47, normalHigh: 53, status: .normal),
                HealthMarker(kind: .sleep, value: back == 1 ? 6.2 : 7.6, normalLow: 6.9, normalHigh: 8.3, status: back == 1 ? .low : .normal,
                             deep: 1.1, rem: 1.6)
            ]
        }
        return health
    }
}
