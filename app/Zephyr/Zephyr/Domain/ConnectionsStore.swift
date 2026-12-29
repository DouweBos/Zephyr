// Domain/ConnectionsStore.swift
// Zephyr
//
// Strava, Garmin, Zwift and intervals.icu behind ZephyrKit's provider protocols: connecting, importing rides, sending
// the coming week's sessions and keeping calendars in step with the plan. The planner never sees which provider a ride came from.

import Foundation
import Observation
import ZephyrKit

typealias ProviderConnection = ActivitySource & WorkoutDestination

@MainActor
@Observable
final class ConnectionsStore {
    let providers: [ProviderConnection]
    private(set) var isImporting = false
    private(set) var lastImport: Date?
    private(set) var lastDelivery: [ProviderID: Date] = [:]
    private(set) var zwiftFolder: ZwiftFolderState = .off
    private(set) var message: String?
    /// Providers whose calendar the rider asked Zephyr to keep in step with the plan, and when each last was.
    private(set) var calendarProviders: Set<ProviderID>
    private(set) var lastCalendarSync: [ProviderID: Date] = [:]
    @ObservationIgnored private var calendarPushed: [ProviderID: [PlannedWorkout]] = [:]
    /// The rider's own suite; nil (the mock) keeps the toggle in memory.
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let training: TrainingStore
    /// Where .zwo files go on the Mac; nil when Zwift isn't installed.
    @ObservationIgnored private let zwiftDirectory: () -> URL?

    enum ZwiftFolderState: Equatable {
        case off
        case synced(URL, count: Int, at: Date)
        case failed(String)
    }

    init(providers: [ProviderConnection], training: TrainingStore, zwiftDirectory: @escaping () -> URL? = { nil },
         defaults: UserDefaults? = nil) {
        self.providers = providers
        self.training = training
        self.zwiftDirectory = zwiftDirectory
        self.defaults = defaults
        let saved = defaults?.stringArray(forKey: Self.calendarKey) ?? []
        calendarProviders = Set(saved.compactMap(ProviderID.init(rawValue:)))
    }

    private static let calendarKey = "calendarProviders"

    func provider(_ id: ProviderID) -> ProviderConnection? { providers.first { $0.providerID == id } }

    func refreshStatuses() async {
        for provider in providers { await provider.refreshStatus() }
    }

    func authorizationURL(for id: ProviderID) async -> URL? {
        do {
            return try await provider(id)?.authorizationURL()
        } catch {
            message = error.localizedDescription
            return nil
        }
    }

    /// `zephyr://connections/<id>?status=…` from the Worker's OAuth callback.
    func handleCallback(_ url: URL) async {
        guard url.host == "connections", let id = ProviderID(rawValue: url.lastPathComponent), let provider = provider(id) else { return }
        do {
            try await provider.completeAuthorization(callback: url)
            message = "Connected to \(id.name)."
            await importActivities()
        } catch {
            message = error.localizedDescription
        }
    }

    func disconnect(_ id: ProviderID) async {
        do {
            try await provider(id)?.disconnect()
            calendarPushed[id] = nil
            lastCalendarSync[id] = nil
        } catch {
            message = error.localizedDescription
        }
    }

    func dismissMessage() { message = nil }

    /// Pulls rides from every connected source since the last import (four months the first time).
    func importActivities() async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        let since = lastImport?.addingTimeInterval(-2 * 86_400) ?? Date.now.addingTimeInterval(-120 * 86_400)
        var incoming: [Activity] = []
        for provider in providers where provider.status.isConnected && provider.capabilities.contains(.activities) {
            do {
                incoming += try await provider.fetchActivities(since: since)
            } catch {
                message = "\(provider.providerID.name): \(error.localizedDescription)"
            }
        }
        let added = training.addActivities(incoming)
        lastImport = .now
        if added > 0 { message = "Imported \(added) \(added == 1 ? "ride" : "rides")." }
    }

    /// Ride sessions in the next 7 days with their templates.
    func upcomingRides(indoorOnly: Bool) -> [(PlannedSession, WorkoutTemplate)] {
        let end = Date.now.addingTimeInterval(7 * 86_400)
        let start = Calendar.training.startOfDay(for: .now)
        return training.plan.weeks.flatMap(\.sessions).compactMap { session in
            guard session.status == .planned, session.date >= start, session.date < end, session.kind.isRide,
                  !indoorOnly || session.kind.variant == .indoor,
                  let template = WorkoutLibrary.template(id: session.kind.templateID) else { return nil }
            return (session, template)
        }
    }

    /// Garmin gets every ride (it guides outdoor ones too); Zwift only the indoor ones, with absolute watts. A calendar
    /// (intervals.icu) only gets the plan when the rider opted in, and then as a full sync that also clears dropped days.
    func sendUpcomingWorkouts() async {
        let ftp = training.ftp
        for provider in providers where provider.status.isConnected && provider.capabilities.contains(.workouts)
            && !provider.capabilities.contains(.calendar) {
            let rides = upcomingRides(indoorOnly: provider.providerID == .zwift)
            let workouts = rides.map { PlannedWorkout(session: $0.0, template: $0.1, ftp: ftp) }
            guard !workouts.isEmpty else { continue }
            do {
                let results = try await provider.send(workouts)
                let sent = results.filter { $0.status == .sent }.count
                lastDelivery[provider.providerID] = .now
                message = "Sent \(sent) \(sent == 1 ? "workout" : "workouts") to \(provider.providerID.name)."
            } catch {
                message = "\(provider.providerID.name): \(error.localizedDescription)"
            }
        }
        calendarPushed = [:]
        await syncCalendars()
        syncZwiftFolder()
    }

    /// Without Zwift partner access the Mac keeps .zwo files in Zwift's workouts folder in step with the plan.
    func syncZwiftFolder() {
        #if os(macOS)
        guard let directory = zwiftDirectory() else {
            zwiftFolder = .failed("Zwift isn't installed (no Documents/Zwift/Workouts folder).")
            return
        }
        do {
            let rides = upcomingRides(indoorOnly: true)
            try ZwoFolderSync(directory: directory).sync(sessions: rides, ftp: training.ftp)
            zwiftFolder = .synced(directory, count: rides.count, at: .now)
        } catch {
            zwiftFolder = .failed(error.localizedDescription)
        }
        #endif
    }

    #if os(macOS)
    /// `~/Documents/Zwift/Workouts/<your Zwift id>/`: the numbered folder Zwift made, or a Zephyr one beside them.
    static func installedZwiftDirectory() -> URL? {
        if let override = LaunchOptions.zwiftFolder { return override }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Zwift/Workouts")
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return nil }
        let user = entries.filter { $0.allSatisfy(\.isNumber) }.min()
        return root.appendingPathComponent(user ?? "Zephyr", isDirectory: true)
    }
    #endif

    /// Destinations that take workouts and are connected, for a single workout's Send menu.
    var workoutDestinations: [ProviderConnection] {
        providers.filter { $0.status.isConnected && $0.capabilities.contains(.workouts) }
    }

    /// Sends one workout (a custom one, say) to a destination for today, at the rider's FTP.
    func send(_ template: WorkoutTemplate, to id: ProviderID) async {
        let session = PlannedSession(id: template.id, date: Calendar.training.startOfDay(for: .now),
                                     kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: template.tss(for: .indoor),
                                     durationMinutes: template.durationMinutes(for: .indoor), isKey: template.category.isKey)
        await send(session, template: template, to: id)
    }

    /// Sends one planned ride, on its own day and as planned (outdoor or indoor), from its session's detail.
    func send(_ session: PlannedSession, to id: ProviderID) async {
        guard let template = WorkoutLibrary.template(id: session.kind.templateID) else { return }
        await send(session, template: template, to: id)
    }

    private func send(_ session: PlannedSession, template: WorkoutTemplate, to id: ProviderID) async {
        guard let provider = provider(id) else { return }
        do {
            let results = try await provider.send([PlannedWorkout(session: session, template: template, ftp: training.ftp)])
            lastDelivery[id] = .now
            message = results.contains { $0.status == .sent } ? "Sent \(template.name) to \(id.name)." : "\(id.name) didn't take it."
        } catch {
            message = "\(id.name): \(error.localizedDescription)"
        }
    }

    /// Writes one workout to the Zwift folder beside the plan's, under a name the plan's sync never removes.
    @discardableResult
    func saveToZwiftFolder(_ template: WorkoutTemplate) -> URL? {
        guard let directory = zwiftDirectory() else {
            message = "Zwift isn't installed (no Documents/Zwift/Workouts folder)."
            return nil
        }
        let safe = template.name.replacingOccurrences(of: "[^A-Za-z0-9]+", with: "-", options: .regularExpression)
        let url = directory.appendingPathComponent("Custom-\(safe).zwo")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try ZwoWriter.xml(for: template, ftp: training.ftp).write(to: url, atomically: true, encoding: .utf8)
            message = "Saved \(template.name) to Zwift's workouts."
            return url
        } catch {
            message = error.localizedDescription
            return nil
        }
    }

    /// A .zwo for sharing from the iPhone (or saving anywhere on the Mac).
    func zwoFile(for session: PlannedSession) -> URL? {
        guard let template = WorkoutLibrary.template(id: session.kind.templateID) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(ZwoWriter.fileName(for: session, template: template))
        try? ZwoWriter.xml(for: template, ftp: training.ftp).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

// MARK: - Calendars

extension ConnectionsStore {
    /// The days a calendar sync owns: today and the six after it, like Send the next 7 days.
    static func calendarWindow(now: Date = .now) -> (from: Date, to: Date) {
        let start = Calendar.training.startOfDay(for: now)
        return (start, start.addingTimeInterval(6 * 86_400))
    }

    func pushesPlan(to id: ProviderID) -> Bool { calendarProviders.contains(id) }

    /// Turning it on puts the coming week on that calendar; turning it off takes Zephyr's entries back off.
    func setPushesPlan(_ on: Bool, to id: ProviderID) async {
        if on { calendarProviders.insert(id) } else { calendarProviders.remove(id) }
        defaults?.set(calendarProviders.map(\.rawValue).sorted(), forKey: Self.calendarKey)
        calendarPushed[id] = nil
        guard let calendar = provider(id) as? any CalendarDestination, calendar.status.isConnected else { return }
        await syncCalendar(calendar, workouts: on ? upcomingWorkouts() : [], announce: true)
    }

    /// Keeps each opted-in calendar in step with the plan; a week that hasn't changed since the last sync isn't sent again.
    func syncCalendars() async {
        let workouts = upcomingWorkouts()
        for id in calendarProviders.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let calendar = provider(id) as? any CalendarDestination, calendar.status.isConnected,
                  calendar.capabilities.contains(.calendar), calendarPushed[id] != workouts else { continue }
            await syncCalendar(calendar, workouts: workouts, announce: false)
        }
    }

    private func upcomingWorkouts() -> [PlannedWorkout] {
        let ftp = training.ftp
        let last = ISO8601.day(Self.calendarWindow().to)
        return upcomingRides(indoorOnly: false).map { PlannedWorkout(session: $0.0, template: $0.1, ftp: ftp) }.filter { $0.date <= last }
    }

    private func syncCalendar(_ calendar: any CalendarDestination, workouts: [PlannedWorkout], announce: Bool) async {
        let id = calendar.providerID
        let window = Self.calendarWindow()
        do {
            let result = try await calendar.syncCalendar(workouts, from: window.from, to: window.to)
            calendarPushed[id] = workouts
            lastCalendarSync[id] = .now
            guard announce else { return }
            let sent = result.results.filter { $0.status == .sent }.count
            message = workouts.isEmpty
                ? "Took Zephyr's workouts off \(id.name)."
                : "Put \(sent) \(sent == 1 ? "workout" : "workouts") on \(id.name)."
        } catch {
            message = "\(id.name): \(error.localizedDescription)"
        }
    }
}
