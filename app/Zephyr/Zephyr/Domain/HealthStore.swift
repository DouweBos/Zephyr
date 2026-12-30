// Domain/HealthStore.swift
// Zephyr
//
// HRV, resting HR and sleep from Health, opted into from Settings, compared with the rider's baseline and kept as
// today's markers in the profile, so readiness on every device counts them.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class HealthStore {
    /// What each marker can say today; empty until read.
    private(set) var readings: [HealthMarker.Kind: HealthBaseline.Reading] = [:]
    private(set) var isEnabled: Bool
    private(set) var isLoading = false
    private(set) var error: String?
    /// The sources that wrote HRV, latest first; the rider can pick one when there are several.
    private(set) var hrvSources: [String] = []
    /// The rider's pick; nil follows the source with the latest reading.
    private(set) var hrvSource: String?
    @ObservationIgnored private var lastRead: HealthReadings?
    /// The days last sent, so coming back to the foreground sends only a change.
    @ObservationIgnored private var sent: [HealthDay] = []
    /// A source change going up; tests wait on it.
    @ObservationIgnored private(set) var upload: Task<Void, Never>?
    @ObservationIgnored private let source: (any HealthReadingsSource)?
    @ObservationIgnored private let training: TrainingStore
    @ObservationIgnored private let defaults: UserDefaults?

    static let enabledKey = "ZephyrHealthReadings"
    static let hrvSourceKey = "ZephyrHealthHRVSource"

    /// No source (the Mac) shows what the iPhone synced instead of a switch.
    var isAvailable: Bool { source?.isAvailable ?? false }
    /// Health could count in readiness but is off: the readiness card links to its settings.
    var offersOptIn: Bool { isAvailable && !isEnabled }

    init(source: (any HealthReadingsSource)?, training: TrainingStore, defaults: UserDefaults?, enabled: Bool? = nil) {
        self.source = source
        self.training = training
        self.defaults = defaults
        isEnabled = enabled ?? defaults?.bool(forKey: Self.enabledKey) ?? false
        hrvSource = defaults?.string(forKey: Self.hrvSourceKey)
    }

    /// Picks the source HRV's baseline is built from; nil goes back to the latest one.
    func pickHRVSource(_ source: String?) {
        hrvSource = source
        defaults?.set(source, forKey: Self.hrvSourceKey)
        guard let lastRead else { return }
        let days = assess(lastRead)
        upload = Task { await send(days) }
    }

    /// Turning it on asks Health for access the first time; turning it off forgets every summary sent.
    func setEnabled(_ enabled: Bool) async {
        isEnabled = enabled
        defaults?.set(enabled, forKey: Self.enabledKey)
        error = nil
        guard enabled else {
            readings = [:]
            sent = []
            await training.clearHealth()
            return
        }
        do {
            try await source?.requestAccess()
        } catch {
            self.error = "Health didn't open: \(error.localizedDescription)"
        }
        await refresh()
    }

    /// Reads the recent week and the baseline before it, and records today's markers.
    func refresh() async {
        guard isEnabled, isAvailable, let source else { return }
        isLoading = true
        defer { isLoading = false }
        let now = training.now()
        let days = HealthBaseline.recentDays + HealthBaseline.baselineDays
        let start = Calendar.training.date(byAdding: .day, value: -days, to: Calendar.training.startOfDay(for: now)) ?? now
        do {
            await send(assess(try await source.readings(from: start, to: now)))
        } catch {
            self.error = "Couldn't read Health: \(error.localizedDescription)"
        }
    }

    private func send(_ days: [HealthDay]) async {
        guard days != sent else { return }
        sent = days
        await training.recordHealth(days)
    }

    /// Today's readings here, and the days the backend scores readiness from.
    private func assess(_ read: HealthReadings) -> [HealthDay] {
        lastRead = read
        hrvSources = HealthBaseline.hrvSources(read)
        readings = HealthBaseline.assess(read, on: training.now(), excluding: training.breakDays, hrvSource: hrvSource)
        return HealthDay.days(from: read, hrvSource: hrvSource)
    }

    static func liveSource() -> (any HealthReadingsSource)? {
        #if os(iOS)
        HealthKitSource()
        #else
        nil
        #endif
    }
}
