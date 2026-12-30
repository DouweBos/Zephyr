// Domain/CalendarSyncStore.swift
// Zephyr
//
// Plan in your calendar: opted into from Settings, keeps each planned session from today on as an event in a calendar
// of Zephyr's own (all day, or timed at the rider's training time), following the plan as it changes.

import Foundation
import Observation
import ZephyrKit

enum PlanCalendarAccess: Equatable, Sendable {
    case notDetermined, granted, denied
}

/// The calendar Zephyr writes to: EventKit on the device, in memory for tests and `-ZephyrMock`.
@MainActor
protocol PlanCalendarWriting: AnyObject {
    var access: PlanCalendarAccess { get }
    /// What Zephyr's calendar is called: "Zephyr · Sam" for a known rider.
    var title: String { get set }
    /// Asks for full access; true once allowed.
    func requestAccess() async throws -> Bool
    /// The events in Zephyr's calendar between the dates, making the calendar if it's missing.
    func events(from start: Date, to end: Date) throws -> [PlanCalendarRecord]
    func apply(_ diff: PlanCalendarDiff) throws
    /// Removes every event Zephyr wrote, and the calendar itself when asked.
    func removeAll(deletingCalendar: Bool) throws
}

@MainActor
@Observable
final class CalendarSyncStore {
    private(set) var isEnabled: Bool
    private(set) var isDenied = false
    private(set) var isSyncing = false
    private(set) var error: String?
    /// What the calendar holds after the last update.
    private(set) var sessionCount = 0
    private(set) var lastDay: Date?
    @ObservationIgnored let calendar: any PlanCalendarWriting
    @ObservationIgnored private let training: TrainingStore
    @ObservationIgnored private let defaults: UserDefaults?
    /// The rider whose plan this is; nil with nobody signed in or in the single-rider mock.
    @ObservationIgnored private let owner: String?
    /// How long plan changes settle before the calendar follows; tests swap in no wait.
    @ObservationIgnored var settle: @MainActor () async -> Void = { try? await Task.sleep(for: .seconds(2)) }
    @ObservationIgnored private(set) var pendingSync: Task<Void, Never>?

    static let enabledKey = "ZephyrPlanCalendar"

    init(calendar: any PlanCalendarWriting, training: TrainingStore, defaults: UserDefaults?, owner: String? = nil,
         riderName: String? = nil, enabled: Bool? = nil) {
        calendar.title = PlanCalendar.calendarTitle(for: riderName)
        self.calendar = calendar
        self.training = training
        self.defaults = defaults
        self.owner = owner
        isEnabled = (enabled ?? defaults?.bool(forKey: Self.enabledKey) ?? false) && calendar.access == .granted
        isDenied = calendar.access == .denied
    }

    /// Turning it on asks for calendar access the first time, then fills the calendar.
    func turnOn() async {
        error = nil
        do {
            let allowed = calendar.access == .granted ? true : try await calendar.requestAccess()
            guard allowed else { return refuse() }
        } catch {
            self.error = "Calendar didn't open: \(error.localizedDescription)"
            return
        }
        isDenied = false
        setEnabled(true)
        await sync()
    }

    /// Removes every event Zephyr wrote, and the Zephyr calendar too when asked.
    func turnOff(deletingCalendar: Bool) async {
        pendingSync?.cancel()
        setEnabled(false)
        error = nil
        do {
            try calendar.removeAll(deletingCalendar: deletingCalendar)
            sessionCount = 0
            lastDay = nil
        } catch {
            self.error = "Couldn't remove Zephyr's events: \(error.localizedDescription)"
        }
    }

    /// Brings the calendar in line with the plan from today on, as the backend words it: writes only what differs.
    /// Offline it waits, so the calendar keeps the last events it had.
    func sync() async {
        guard isEnabled else { return }
        guard calendar.access == .granted else { return refuse() }
        guard let api = training.api, training.canAsk() else { return }
        isSyncing = true
        defer { isSyncing = false }
        guard let answers = try? await api.planCalendarEvents() else { return }
        let desired = answers.compactMap { PlanCalendar.event(from: $0, owner: owner) }
        let today = training.now()
        do {
            let start = Calendar.training.startOfDay(for: today)
            let existing = try calendar.events(from: start, to: PlanCalendar.searchEnd(for: training.plan, from: today))
            let diff = PlanCalendar.diff(desired: desired, existing: existing)
            if !diff.isEmpty { try calendar.apply(diff) }
            sessionCount = desired.count
            lastDay = desired.last?.day
            error = nil
        } catch {
            self.error = "Couldn't update your calendar: \(error.localizedDescription)"
        }
    }

    /// Follows the plan (the FTP its targets are scaled to, the training times, the rides that finish it) wherever it
    /// changes: here, a replan or a sync pull.
    func observePlan() {
        withObservationTracking {
            _ = training.plan
            _ = training.ftp
            _ = training.profile.trainingTimes
            _ = training.activities
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.scheduleSync()
                self?.observePlan()
            }
        }
    }

    /// Debounced, so a burst of edits writes once.
    func scheduleSync() {
        guard isEnabled else { return }
        pendingSync?.cancel()
        pendingSync = Task { [weak self, settle] in
            await settle()
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    private func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults?.set(enabled, forKey: Self.enabledKey)
    }

    private func refuse() {
        isDenied = true
        setEnabled(false)
    }
}
