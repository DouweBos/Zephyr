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
    /// The Zwift profile folder this rider picked, when Zwift holds several (riders sharing the Mac each have one).
    private(set) var zwiftProfile: String?
    /// A service just connected that takes rides, offered once to receive the last 90 days of them.
    private(set) var pastRidesOffer: ProviderID?
    private(set) var isUploadingPastRides = false
    private(set) var message: String?
    /// A provider's failure, for anonymous error reports.
    @ObservationIgnored var onError: ((any Error) -> Void)?
    /// Providers whose calendar the rider asked Zephyr to keep in step with the plan, and when each last was.
    private(set) var calendarProviders: Set<ProviderID>
    private(set) var lastCalendarSync: [ProviderID: Date] = [:]
    @ObservationIgnored private var calendarPushed: [ProviderID: [PlannedWorkout]] = [:]
    /// What Garmin and Zwift last received, so a replan sends only the rides it changed; kept in the rider's settings.
    @ObservationIgnored private var deliveries: DeliveryLedger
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
        zwiftProfile = defaults?.string(forKey: Self.zwiftProfileKey)
        pastRidesOffered = Set(defaults?.stringArray(forKey: Self.pastRidesKey) ?? [])
        deliveries = defaults?.data(forKey: Self.deliveriesKey).flatMap { try? JSONDecoder().decode(DeliveryLedger.self, from: $0) }
            ?? DeliveryLedger()
    }

    private static let calendarKey = "calendarProviders"
    private static let zwiftProfileKey = "zwiftProfileFolder"
    private static let deliveriesKey = "workoutDeliveries"
    private static let pastRidesKey = "pastRidesOffered"
    /// Past rides offered on connecting intervals.icu: 90 days lets its fitness curve (a 42-day average) settle.
    static let pastRidesDays = 90
    @ObservationIgnored private var pastRidesOffered: Set<String> = []

    func provider(_ id: ProviderID) -> ProviderConnection? { providers.first { $0.providerID == id } }

    func refreshStatuses() async {
        for provider in providers { await provider.refreshStatus() }
    }

    func authorizationURL(for id: ProviderID) async -> URL? {
        do {
            return try await provider(id)?.authorizationURL()
        } catch {
            message = error.localizedDescription
            onError?(error)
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
            offerPastRides(to: id)
        } catch {
            message = error.localizedDescription
            onError?(error)
        }
    }

    func disconnect(_ id: ProviderID) async {
        do {
            try await provider(id)?.disconnect()
            calendarPushed[id] = nil
            deliveries.forget(id)
            saveDeliveries()
            lastCalendarSync[id] = nil
        } catch {
            message = error.localizedDescription
            onError?(error)
        }
    }

    func dismissMessage() { message = nil }

    // MARK: - Past rides

    /// intervals.icu only sees rides from connecting on; once, it's offered the last 90 days the server holds.
    private func offerPastRides(to id: ProviderID) {
        guard id == .intervals, !pastRidesOffered.contains(id.rawValue), provider(id) is any RideBackfilling else { return }
        pastRidesOffered.insert(id.rawValue)
        defaults?.set(pastRidesOffered.sorted(), forKey: Self.pastRidesKey)
        pastRidesOffer = id
    }

    func uploadPastRides() async {
        guard let id = pastRidesOffer, let provider = provider(id) as? any RideBackfilling else { return }
        pastRidesOffer = nil
        isUploadingPastRides = true
        defer { isUploadingPastRides = false }
        do {
            let result = try await provider.uploadPastRides(days: Self.pastRidesDays)
            let sent = result.sent + result.already
            message = sent == 0
                ? "No Zephyr rides from the last \(Self.pastRidesDays) days to send to \(id.name)."
                : "Sent \(sent) \(sent == 1 ? "ride" : "rides") from the last \(Self.pastRidesDays) days to \(id.name)."
                    + (result.failed > 0 ? " \(result.failed) didn't go; they're not retried." : "")
        } catch {
            message = "\(id.name): \(error.localizedDescription)"
            onError?(error)
        }
    }

    func declinePastRides() { pastRidesOffer = nil }

    /// Pulls rides from every connected source since the last import (four months the first time).
    func importActivities() async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        let since = lastImport?.addingTimeInterval(-2 * 86_400) ?? Date.now.addingTimeInterval(-120 * 86_400)
        var incoming: [Activity] = []
        var added = 0
        for provider in providers where provider.status.isConnected && provider.capabilities.contains(.activities) {
            // A provider linked through the Worker imports there: the backend pulls, scores and replans.
            if provider is WorkerConnection {
                added += await training.importRides(provider.providerID, after: since) ?? 0
                continue
            }
            do {
                incoming += try await provider.fetchActivities(since: since)
            } catch {
                message = "\(provider.providerID.name): \(error.localizedDescription)"
                onError?(error)
            }
        }
        added += await training.addActivities(incoming)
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
        for provider in workoutPushDestinations {
            let workouts = upcomingWorkouts(for: provider.providerID)
            guard !workouts.isEmpty else { continue }
            if let sent = await deliver(workouts, upcoming: workouts, to: provider) {
                message = "Sent \(sent) \(sent == 1 ? "workout" : "workouts") to \(provider.providerID.name)."
            }
        }
        calendarPushed = [:]
        await syncCalendars()
        syncZwiftFolder()
    }

    /// After a replan: each connected destination gets only the coming rides it hasn't had in this form. Quiet, as it
    /// runs after every plan change; the card's "last sent" shows it went.
    func sendChangedWorkouts() async {
        for provider in workoutPushDestinations {
            let upcoming = upcomingWorkouts(for: provider.providerID)
            let changed = deliveries.changed(upcoming, for: provider.providerID)
            guard !changed.isEmpty else { continue }
            _ = await deliver(changed, upcoming: upcoming, to: provider)
        }
    }

    /// Destinations that take workouts one by one (Garmin, Zwift), not as a calendar.
    private var workoutPushDestinations: [ProviderConnection] {
        providers.filter { $0.status.isConnected && $0.capabilities.contains(.workouts) && !$0.capabilities.contains(.calendar) }
    }

    private func upcomingWorkouts(for id: ProviderID) -> [PlannedWorkout] {
        let ftp = training.ftp
        return upcomingRides(indoorOnly: id == .zwift).map { PlannedWorkout(session: $0.0, template: $0.1, ftp: ftp) }
    }

    /// Sends and records; the number sent, or nil when it failed.
    private func deliver(_ workouts: [PlannedWorkout], upcoming: [PlannedWorkout], to provider: ProviderConnection) async -> Int? {
        do {
            let results = try await provider.send(workouts)
            deliveries.record(workouts, results: results, upcoming: upcoming, for: provider.providerID)
            saveDeliveries()
            lastDelivery[provider.providerID] = .now
            return results.filter { $0.status == .sent }.count
        } catch {
            message = "\(provider.providerID.name): \(error.localizedDescription)"
            onError?(error)
            return nil
        }
    }

    private func saveDeliveries() {
        defaults?.set(try? JSONEncoder().encode(deliveries), forKey: Self.deliveriesKey)
    }

    /// Without Zwift partner access the Mac keeps .zwo files in Zwift's workouts folder in step with the plan.
    func syncZwiftFolder() {
        #if os(macOS)
        guard let directory = riderZwiftDirectory() else {
            zwiftFolder = .failed("Zwift isn't installed (no Documents/Zwift/Workouts folder).")
            return
        }
        do {
            let rides = upcomingRides(indoorOnly: true)
            try ZwoFolderSync(directory: directory).sync(sessions: rides, ftp: training.ftp)
            zwiftFolder = .synced(directory, count: rides.count, at: .now)
        } catch {
            zwiftFolder = .failed(error.localizedDescription)
            onError?(error)
        }
        #endif
    }

    /// The numbered profile folders Zwift made under its workouts folder, one per Zwift account that rode on this Mac.
    var zwiftProfiles: [String] {
        guard let base = zwiftDirectory() else { return [] }
        return Self.zwiftProfiles(in: base)
    }

    static func zwiftProfiles(in base: URL) -> [String] {
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? []
        return entries.filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }.sorted()
    }

    /// This rider's folder: the profile they picked, else Zwift's only (or first) profile; a folder without profiles is used as is.
    func riderZwiftDirectory() -> URL? {
        guard let base = zwiftDirectory() else { return nil }
        let profiles = Self.zwiftProfiles(in: base)
        guard let first = profiles.first else { return base }
        let chosen = zwiftProfile.flatMap { profiles.contains($0) ? $0 : nil } ?? first
        return base.appendingPathComponent(chosen, isDirectory: true)
    }

    /// Picks the rider's own Zwift profile folder; the plan's workouts move there with the next sync.
    func chooseZwiftProfile(_ id: String) {
        guard id != zwiftProfile else { return }
        // Zephyr's files leave the folder the rider no longer uses, so the other rider's Zwift doesn't show them.
        #if os(macOS)
        if let previous = riderZwiftDirectory() { try? ZwoFolderSync(directory: previous).sync(sessions: [], ftp: training.ftp) }
        #endif
        zwiftProfile = id
        defaults?.set(id, forKey: Self.zwiftProfileKey)
        syncZwiftFolder()
    }

    #if os(macOS)
    /// `~/Documents/Zwift/Workouts/`, whose numbered folders are Zwift's profiles, or a Zephyr folder in it while there are none.
    static func installedZwiftDirectory() -> URL? {
        if let override = LaunchOptions.zwiftFolder { return override }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Zwift/Workouts")
        guard FileManager.default.fileExists(atPath: root.path) else { return nil }
        return zwiftProfiles(in: root).isEmpty ? root.appendingPathComponent("Zephyr", isDirectory: true) : root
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
            onError?(error)
        }
    }

    /// Writes one workout to the Zwift folder beside the plan's, under a name the plan's sync never removes.
    @discardableResult
    func saveToZwiftFolder(_ template: WorkoutTemplate) -> URL? {
        guard let directory = riderZwiftDirectory() else {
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
            onError?(error)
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
            onError?(error)
        }
    }
}
