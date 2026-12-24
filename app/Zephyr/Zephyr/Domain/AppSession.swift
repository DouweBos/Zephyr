// Domain/AppSession.swift
// Zephyr
//
// Owns the stores and the navigation they share; menus, the Edge remote and `-ZephyrAction` go through `handle(_:)`.

import Foundation
import Observation
import ZephyrAuth
import ZephyrKit

@MainActor
@Observable
final class AppSession {
    let catalog: CatalogStore
    let training: TrainingStore
    let connections: ConnectionsStore
    let weather: WeatherStore
    let account: AccountStore
    @ObservationIgnored let trainer: any TrainerControlling
    let isMock: Bool

    var selectedTab: AppTab = .today
    /// The session shown in detail (pushed on iPhone, in the detail column on the Mac).
    var openSessionID: String?
    private(set) var ride: RideViewModel?
    private(set) var strength: StrengthSessionTarget?
    var showsOnboarding = false
    var showsSignIn = false
    private(set) var toast: String?
    /// How long local changes settle before they sync.
    @ObservationIgnored var autoSyncDelay: Duration = .seconds(5)
    @ObservationIgnored private var autoSync: Task<Void, Never>?
    @ObservationIgnored private var started = false

    struct StrengthSessionTarget: Identifiable, Equatable {
        var id: String { session?.id ?? template.id }
        var session: PlannedSession?
        var template: StrengthSessionTemplate
    }

    init(catalog: CatalogStore, training: TrainingStore, connections: ConnectionsStore, weather: WeatherStore,
         account: AccountStore, trainer: any TrainerControlling, isMock: Bool) {
        self.catalog = catalog
        self.training = training
        self.connections = connections
        self.weather = weather
        self.account = account
        self.trainer = trainer
        self.isMock = isMock
        showsOnboarding = !training.onboarded || LaunchOptions.forceOnboarding
        training.onLocalChange = { [weak self] in self?.scheduleSync() }
        catalog.onChange = { [weak training] in training?.catalogDidChange() }
    }

    // MARK: - Factories

    static func live() -> AppSession {
        let auth = ClerkAccountAuth()
        let api = ZephyrAPI(baseURL: AppConfig.apiBaseURL) { [auth] in try await auth.token() }
        // The catalog loads first: plans are built from it.
        let catalog = CatalogStore(api: api, cacheURL: CatalogStore.liveCacheURL)
        let training = TrainingStore(store: FileLocalStore())
        let providers: [ProviderConnection] = ProviderID.allCases.map { WorkerConnection($0, api: api) }
        return AppSession(
            catalog: catalog,
            training: training,
            connections: ConnectionsStore(providers: providers, training: training, zwiftDirectory: liveZwiftDirectory),
            weather: WeatherStore(provider: WeatherKitProvider(), location: CoreLocationProvider()),
            account: AccountStore(auth: auth, api: api),
            trainer: BluetoothTrainer(),
            isMock: false)
    }

    /// Fixture rider with four months of history, mock providers, weather, trainer and sign-in.
    static func mock(onboarded: Bool = true, signedIn: Bool = LaunchOptions.signedIn,
                     transport: any HTTPTransport = OfflineTransport()) -> AppSession {
        let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.invalid")!, transport: transport) { "mock-token" }
        let catalog = CatalogStore(api: api, cacheURL: nil, cached: MockCatalog.catalog)
        let training = TrainingStore(store: MemoryLocalStore(mockSnapshot(onboarded: onboarded)))
        let providers: [ProviderConnection] = [
            MockConnection(.strava, connected: true, activities: [mockStravaRide()]),
            MockConnection(.garmin, connected: true),
            MockConnection(.zwift, connected: false)
        ]
        return AppSession(
            catalog: catalog,
            training: training,
            connections: ConnectionsStore(providers: providers, training: training, zwiftDirectory: mockZwiftDirectory),
            weather: WeatherStore(provider: MockWeatherProvider(), location: MockLocation()),
            account: AccountStore(auth: MockAccountAuth(signedIn: signedIn), api: api),
            trainer: MockTrainer(),
            isMock: true)
    }

    static func preview(onboarded: Bool = true) -> AppSession {
        let session = mock(onboarded: onboarded, signedIn: true)
        session.weather.loadForPreview(Fixtures.forecast(), place: "Utrecht")
        return session
    }

    private static func liveZwiftDirectory() -> URL? {
        #if os(macOS)
        ConnectionsStore.installedZwiftDirectory()
        #else
        nil
        #endif
    }

    /// The mock never touches the real Zwift folder: `-ZephyrZwiftFolder` or a scratch folder.
    private static func mockZwiftDirectory() -> URL? {
        LaunchOptions.zwiftFolder ?? FileManager.default.temporaryDirectory.appendingPathComponent("ZephyrMockZwift", isDirectory: true)
    }

    /// Today's ride, waiting on the mock Strava for the first import.
    private static func mockStravaRide() -> Activity {
        var ride = Fixtures.recordedRide(on: .now)
        ride.id = "strava-mock-today"
        ride.source = .strava
        ride.name = "Lunch Ride"
        return ride
    }

    private static func mockSnapshot(onboarded: Bool) -> LocalSnapshot {
        var activities = Fixtures.activities()
        // The fixture import ride arrives through the mock Strava connection instead.
        activities.removeAll { Calendar.training.isDateInToday($0.startDate) }
        return LocalSnapshot(profile: Fixtures.athlete, onboarded: onboarded, plan: nil,
                             activities: onboarded ? activities : [], changes: [:])
    }

    // MARK: - Lifecycle

    func start() async {
        if let tab = LaunchOptions.tab { selectedTab = tab }
        if LaunchOptions.openSession == "today" { openSessionID = training.todaysSessions.first?.id }
        await catalog.refresh()
        await account.load()
        async let weatherRefresh: Void = weather.refresh()
        async let statuses: Void = connections.refreshStatuses()
        _ = await (weatherRefresh, statuses)
        if let action = LaunchOptions.action { await handle(action) }
        await account.sync(training)
        connections.syncZwiftFolder()
        started = true
    }

    /// Back in the foreground: pick up what other devices changed meanwhile.
    func didBecomeActive() async {
        guard started else { return }
        if let last = account.lastSync, Date.now.timeIntervalSince(last) < 30 { return }
        await account.sync(training)
    }

    /// Debounced: a burst of edits (a swap, then a variant) syncs once.
    func scheduleSync() {
        guard account.isSignedIn else { return }
        autoSync?.cancel()
        autoSync = Task { [weak self, autoSyncDelay] in
            try? await Task.sleep(for: autoSyncDelay)
            guard !Task.isCancelled, let self else { return }
            await account.sync(training)
        }
    }

    func handleOpenURL(_ url: URL) async {
        await connections.handleCallback(url)
    }

    // MARK: - Actions

    func handle(_ action: ZephyrAction) async {
        switch action {
        case .startRide:
            startRide(training.todaysSessions.first { $0.kind.isRide })
        case .startStrength:
            startStrength(training.todaysSessions.first { $0.kind.isStrength })
        case .replanTired:
            training.replanTired()
            show("Eased the next days. Your form comes first.")
        case .shuffleToday:
            shuffleToday()
        case .importActivities:
            await connections.importActivities()
        case .syncNow:
            await account.sync(training)
            await connections.sendUpcomingWorkouts()
        case .sendWorkouts:
            await connections.sendUpcomingWorkouts()
        case .refreshWeather:
            await weather.refresh()
        case .signOut:
            await account.signOut()
        }
        if let message = connections.message {
            show(message)
            connections.dismissMessage()
        }
        connections.syncZwiftFolder()
    }

    func perform(_ action: ZephyrAction) {
        Task { await handle(action) }
    }

    func openSession(_ id: String?) { openSessionID = id }

    func select(_ tab: AppTab) { selectedTab = tab }

    /// Starts an indoor ride for a planned session, or a free endurance ride when there's none.
    func startRide(_ session: PlannedSession?) {
        let template = session.flatMap { WorkoutLibrary.template(id: $0.kind.templateID) }
            ?? WorkoutLibrary.template(id: "end-60")
            ?? WorkoutLibrary.all[0]
        startRide(template: template, session: session)
    }

    /// Any library workout, planned or not.
    func startRide(template: WorkoutTemplate, session: PlannedSession? = nil) {
        let ride = RideViewModel(session: session, template: template, ftp: training.ftp, profile: training.profile, trainer: trainer)
        ride.onFinish = { [weak self] activity in self?.finishRide(activity) }
        ride.onAcceptFTP = { [weak self] ftp in self?.setFTP(ftp) }
        self.ride = ride
    }

    func closeRide() {
        ride?.discard()
        ride = nil
    }

    private func finishRide(_ activity: Activity) {
        _ = training.addActivities([activity])
        Haptics.play(.success)
        show("Ride saved. \(Int(activity.tss ?? 0)) TSS.")
    }

    /// From a test result: the rider's FTP becomes a fixed value, which they can hand back to the estimate in Settings.
    func setFTP(_ watts: Double) {
        training.updateProfile { $0.ftpOverride = watts.rounded() }
        show("FTP set to \(Int(watts.rounded())) W.")
    }

    func checkIn(_ feeling: Feeling) {
        training.checkIn(feeling)
        Haptics.play(.tap)
    }

    private func shuffleToday() {
        guard let session = training.todaysSessions.first(where: { $0.kind.isRide && $0.status == .planned }) else { return }
        shuffle(session)
    }

    func shuffle(_ session: PlannedSession) {
        if let next = training.shuffle(session) {
            show("Swapped for \(next.name).")
        } else {
            show("Nothing similar fits this day.")
        }
    }

    func deleteActivity(_ activity: Activity) {
        training.deleteActivity(id: activity.id)
        show("Deleted \(activity.name).")
    }

    func startStrength(_ session: PlannedSession?) {
        guard let template = session.flatMap({ StrengthLibrary.session(id: $0.kind.templateID) })
            ?? StrengthLibrary.closest(toTSS: 35, preferring: training.currentWeek?.phase == .build ? .maintenance : .foundation)
        else { return }
        strength = StrengthSessionTarget(session: session, template: template)
    }

    func closeStrength() { strength = nil }

    func logStrength(_ log: StrengthLog) {
        let activity = training.logStrength(log, sessionID: strength?.session?.id)
        strength = nil
        Haptics.play(.success)
        show("Strength logged. \(Int(activity.tss ?? 0)) TSS.")
    }

    func completeOnboarding(_ profile: AthleteProfile) {
        training.completeOnboarding(profile)
        showsOnboarding = false
    }

    func show(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(for: .seconds(3))
            if toast == message { toast = nil }
        }
    }

    func dismissToast() { toast = nil }
}

/// Every request fails as offline: the mock never touches the network.
struct OfflineTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
}
