// Domain/ConnectionsStore.swift
// Zephyr
//
// Strava, Garmin, Zwift and intervals.icu behind ZephyrKit's provider protocols: connecting and importing rides. The
// backend builds and sends workouts, keeps calendars and sends what a replan changed; the account's settings for that
// live there. The Mac writes the .zwo files the backend builds into Zwift's folder.

import Foundation
import Observation
import ZephyrKit

typealias ProviderConnection = ActivitySource & WorkoutDestination

@MainActor
@Observable
final class ConnectionsStore {
    let providers: [ProviderConnection]
    private(set) var isImporting = false
    private(set) var isImportingFile = false
    private(set) var lastImport: Date?
    private(set) var zwiftFolder: ZwiftFolderState = .off
    /// The Zwift profile folder this rider picked, when Zwift holds several (riders sharing the Mac each have one).
    private(set) var zwiftProfile: String?
    /// A service just connected that takes rides, offered once per account to receive the last 90 days of them.
    private(set) var pastRidesOffer: ProviderID?
    private(set) var isUploadingPastRides = false
    private(set) var message: String?
    /// The account's sending settings from the backend: calendar toggles, auto-send, when each destination last got workouts.
    private(set) var delivery: DeliveryState?
    /// A provider's failure, for anonymous error reports.
    @ObservationIgnored var onError: ((any Error) -> Void)?
    /// The rider's own suite, for the Zwift profile folder only; nil (the mock) keeps it in memory.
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
        zwiftProfile = defaults?.string(forKey: Self.zwiftProfileKey)
    }

    private static let zwiftProfileKey = "zwiftProfileFolder"
    /// Past rides offered on connecting intervals.icu: 90 days lets its fitness curve (a 42-day average) settle.
    static let pastRidesDays = 90
    static let needsConnection = "Needs a connection: Zephyr sends workouts from its server."

    private var api: ZephyrAPI? { training.api }

    func provider(_ id: ProviderID) -> ProviderConnection? { providers.first { $0.providerID == id } }

    func refreshStatuses() async {
        for provider in providers { await provider.refreshStatus() }
        await refreshDelivery()
    }

    func refreshDelivery() async {
        guard let api else { return }
        if let state = try? await api.delivery() { delivery = state }
    }

    func authorizationURL(for id: ProviderID) async -> URL? {
        do {
            return try await provider(id)?.authorizationURL()
        } catch {
            fail(error)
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
            await offerPastRides(to: id)
        } catch {
            fail(error)
        }
    }

    func disconnect(_ id: ProviderID) async {
        do {
            try await provider(id)?.disconnect()
            await refreshDelivery()
        } catch {
            fail(error)
        }
    }

    func dismissMessage() { message = nil }

    private func fail(_ error: any Error, _ prefix: String? = nil) {
        message = [prefix, error.localizedDescription].compactMap(\.self).joined(separator: ": ")
        onError?(error)
    }

    // MARK: - Past rides

    /// intervals.icu only sees rides from connecting on; once per account, it's offered the last 90 days the server holds.
    private func offerPastRides(to id: ProviderID) async {
        guard id == .intervals, provider(id) is any RideBackfilling, let api,
              let state = try? await api.delivery(), !state.pastRidesOffered.contains(id.rawValue) else { return }
        delivery = (try? await api.updateDelivery(pastRidesOffered: state.pastRidesOffered + [id.rawValue])) ?? state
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
            fail(error, id.name)
        }
    }

    func declinePastRides() { pastRidesOffer = nil }

    // MARK: - Rides in

    /// Each connected source's rides since the last import (four months the first time), pulled, scored and replanned
    /// by the backend.
    func importActivities() async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        let since = lastImport?.addingTimeInterval(-2 * 86_400) ?? Date.now.addingTimeInterval(-120 * 86_400)
        var added = 0
        for provider in providers where provider.status.isConnected && provider.capabilities.contains(.activities) {
            added += await training.importRides(provider.providerID, after: since) ?? 0
        }
        lastImport = .now
        if added > 0 { message = "Imported \(added) \(added == 1 ? "ride" : "rides")." }
    }

    /// A .fit, .gpx or .tcx ride file: the backend reads it into the history, replans and sends it on to the connected
    /// services that take rides.
    func importRideFile(_ url: URL) async {
        isImportingFile = true
        defer { isImportingFile = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            message = "Zephyr couldn't open “\(url.lastPathComponent)”. Check it's downloaded and try again."
            return
        }
        guard let answer = await training.importRideFile(data, fileName: url.lastPathComponent) else { return }
        let name = answer.replan.activity?.name ?? "the ride"
        let sentTo = answer.uploads.filter { $0.value == "sent" }.keys.compactMap(ProviderID.init(rawValue:)).map(\.name).sorted()
        message = (answer.replan.added ?? 0) > 0 ? "Imported \(name)." : "\(name) was already in your rides; updated it."
        if !sentTo.isEmpty { message! += " Sent it to \(sentTo.joined(separator: " and "))." }
        lastImport = .now
    }

    // MARK: - Workouts out

    /// Destinations that take workouts and are connected, for a single workout's Send menu.
    var workoutDestinations: [ProviderConnection] {
        providers.filter { $0.status.isConnected && $0.capabilities.contains(.workouts) }
    }

    /// Destinations the backend sends workouts to one by one (Garmin, Zwift), not as a calendar.
    var pushDestinations: [ProviderConnection] {
        workoutDestinations.filter { !$0.capabilities.contains(.calendar) }
    }

    func lastDelivery(_ id: ProviderID) -> Date? { delivery?.destination(id)?.lastSentAt.map(Self.date) }
    func lastCalendarSync(_ id: ProviderID) -> Date? { delivery?.destination(id)?.lastCalendarAt.map(Self.date) }
    private static func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

    /// Whether a replan, from any client, sends the connected destinations the rides it changed (the account's setting).
    var autoSend: Bool { delivery?.autoSend ?? true }

    func setAutoSend(_ on: Bool) async {
        guard let api else { return message = Self.needsConnection }
        do {
            delivery = try await api.updateDelivery(autoSend: on)
        } catch {
            fail(error)
        }
    }

    /// The backend builds the next seven days' rides at the rider's FTP: Garmin gets every ride (it guides outdoor ones
    /// too), Zwift only the indoor ones, and a calendar the rider turned on gets the week. The Zwift folder follows.
    func sendUpcomingWorkouts() async {
        guard let api else { return message = Self.needsConnection }
        do {
            let answer = try await api.sendPlan()
            var lines = answer.deliveries.map { delivery in
                let name = ProviderID(rawValue: delivery.provider)?.name ?? delivery.provider
                return delivery.failed ? "\(name) didn't answer."
                    : "Sent \(delivery.sent) \(delivery.sent == 1 ? "workout" : "workouts") to \(name)."
            }
            for id in ProviderID.allCases where pushesPlan(to: id) {
                let put = try await api.setCalendar(id, on: true)
                lines.append("Put \(put.sent) \(put.sent == 1 ? "workout" : "workouts") on \(id.name).")
            }
            if !lines.isEmpty { message = lines.joined(separator: " ") }
            await refreshDelivery()
        } catch {
            fail(error)
        }
        await syncZwiftFolder()
    }

    /// Sends one workout (a custom one, say) on its own to a destination, for today and indoors, at the rider's FTP.
    func send(_ template: WorkoutTemplate, to id: ProviderID) async {
        await send(name: template.name, to: id) { try await $0.sendPlan(to: id, workoutID: template.id) }
    }

    /// Sends one planned ride, on its own day and as planned (outdoor or indoor), from its session's detail.
    func send(_ session: PlannedSession, to id: ProviderID) async {
        let name = session.rideTemplate?.name ?? "the workout"
        await send(name: name, to: id) { try await $0.sendPlan(to: id, sessionIDs: [session.id]) }
    }

    private func send(name: String, to id: ProviderID, _ call: (ZephyrAPI) async throws -> PlanSendAnswer) async {
        guard let api else { return message = Self.needsConnection }
        do {
            let answer = try await call(api)
            message = (answer.deliveries.first?.sent ?? 0) > 0 ? "Sent \(name) to \(id.name)." : "\(id.name) didn't take it."
            await refreshDelivery()
        } catch {
            fail(error, id.name)
        }
    }

    /// A .zwo for sharing, as the backend builds it at the rider's FTP.
    func zwoFile(for session: PlannedSession) async throws -> ZwoFile {
        guard let api else { throw ConnectionError.unavailable(Self.needsConnection) }
        guard let file = try await api.planZwo(sessionID: session.id).first else { throw ConnectionError.unavailable("No workout to share.") }
        return file
    }

    func zwoFile(for template: WorkoutTemplate) async throws -> ZwoFile {
        guard let api else { throw ConnectionError.unavailable(Self.needsConnection) }
        return try await api.workoutZwo(id: template.id)
    }
}

// MARK: - Calendars

extension ConnectionsStore {
    /// The account's toggle, the same on every device.
    func pushesPlan(to id: ProviderID) -> Bool { delivery?.destination(id)?.calendar == true }

    /// Turning it on puts the coming week on that calendar and has the backend keep it in step after every replan;
    /// turning it off takes Zephyr's entries back off.
    func setPushesPlan(_ on: Bool, to id: ProviderID) async {
        guard let api else { return message = Self.needsConnection }
        do {
            let answer = try await api.setCalendar(id, on: on)
            message = on
                ? "Put \(answer.sent) \(answer.sent == 1 ? "workout" : "workouts") on \(id.name)."
                : "Took Zephyr's workouts off \(id.name)."
            await refreshDelivery()
        } catch {
            fail(error, id.name)
        }
    }
}

// MARK: - The Zwift folder

extension ConnectionsStore {
    /// Without Zwift partner access the Mac keeps the .zwo files the backend builds in Zwift's workouts folder.
    func syncZwiftFolder() async {
        #if os(macOS)
        guard let directory = riderZwiftDirectory() else {
            zwiftFolder = .failed("Zwift isn't installed (no Documents/Zwift/Workouts folder).")
            return
        }
        guard let api else { return }
        do {
            let files = try await api.planZwo()
            try ZwoFolderSync(directory: directory).sync(files)
            zwiftFolder = .synced(directory, count: files.count, at: .now)
        } catch is URLError {
            // Offline the folder keeps the files it has; the next sync catches up.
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
    func chooseZwiftProfile(_ id: String) async {
        guard id != zwiftProfile else { return }
        // Zephyr's files leave the folder the rider no longer uses, so the other rider's Zwift doesn't show them.
        #if os(macOS)
        if let previous = riderZwiftDirectory() { try? ZwoFolderSync(directory: previous).sync([]) }
        #endif
        zwiftProfile = id
        defaults?.set(id, forKey: Self.zwiftProfileKey)
        await syncZwiftFolder()
    }

    /// Writes one workout, as the backend builds it, to the Zwift folder beside the plan's.
    @discardableResult
    func saveToZwiftFolder(_ template: WorkoutTemplate) async -> URL? {
        guard let directory = riderZwiftDirectory() else {
            message = "Zwift isn't installed (no Documents/Zwift/Workouts folder)."
            return nil
        }
        do {
            let url = try ZwoFolderSync(directory: directory).write(try await zwoFile(for: template))
            message = "Saved \(template.name) to Zwift's workouts."
            return url
        } catch {
            fail(error)
            return nil
        }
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
}
