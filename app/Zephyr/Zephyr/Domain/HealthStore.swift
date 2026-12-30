// Domain/HealthStore.swift
// Zephyr
//
// HRV, resting HR and sleep from Health, opted into from Settings, sent up as daily summaries; the backend compares them
// with the rider's baseline, so readiness on every device counts them, and this shows what it answered.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class HealthStore {
    /// What the backend says of each marker today; no data when Health gave nothing to send, empty until read.
    var readings: [HealthMarker.Kind: HealthBaseline.Reading] {
        guard isEnabled else { return [:] }
        if let answered = training.todayAnswer?.healthReadings, !answered.isEmpty { return answered }
        return readNothing ? Dictionary(uniqueKeysWithValues: HealthMarker.Kind.allCases.map { ($0, .noData) }) : [:]
    }
    /// The last read found no days to send.
    private var readNothing = false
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
        let days = summarize(lastRead)
        upload = Task { await send(days) }
    }

    /// Turning it on asks Health for access the first time; turning it off forgets every summary sent.
    func setEnabled(_ enabled: Bool) async {
        isEnabled = enabled
        defaults?.set(enabled, forKey: Self.enabledKey)
        error = nil
        guard enabled else {
            sent = []
            readNothing = false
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

    /// Reads the recent week and the baseline before it, and sends the days for the backend to compare.
    func refresh() async {
        guard isEnabled, isAvailable, let source else { return }
        isLoading = true
        defer { isLoading = false }
        let now = training.now()
        let days = HealthBaseline.recentDays + HealthBaseline.baselineDays
        let start = Calendar.training.date(byAdding: .day, value: -days, to: Calendar.training.startOfDay(for: now)) ?? now
        do {
            await send(summarize(try await source.readings(from: start, to: now)))
        } catch {
            self.error = "Couldn't read Health: \(error.localizedDescription)"
        }
    }

    private func send(_ days: [HealthDay]) async {
        guard days != sent else { return }
        sent = days
        await training.recordHealth(days)
    }

    /// The days the backend scores readiness from, HRV from one source only (the pick, else the latest): devices disagree
    /// by up to a third, so mixing them would move the baseline, not the rider.
    private func summarize(_ read: HealthReadings) -> [HealthDay] {
        lastRead = read
        hrvSources = HealthBaseline.hrvSources(read)
        readNothing = read.hrv.isEmpty && read.restingHeartRate.isEmpty && read.sleep.isEmpty
        let source = hrvSource.flatMap { hrvSources.contains($0) ? $0 : nil } ?? hrvSources.first
        return HealthDay.days(from: read, hrvSource: source)
    }

    static func liveSource() -> (any HealthReadingsSource)? {
        #if os(iOS)
        HealthKitSource()
        #else
        nil
        #endif
    }
}
