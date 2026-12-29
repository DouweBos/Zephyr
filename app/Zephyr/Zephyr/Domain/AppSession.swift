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
    /// HRV, resting HR and sleep from Health on iPhone (fixtures in the mock), once the rider opts in.
    let health: HealthStore
    @ObservationIgnored let trainer: any TrainerControlling
    /// Game controllers, remotes and Zwift's controllers shifting and marking laps in a ride.
    let shifters: HardwareShifters
    /// GPX routes built into islands of their own.
    let importedRoutes: ImportedRouteStore
    /// Finds places for the route builder's map: MapKit on the device, fixed places in the mock.
    @ObservationIgnored let placeSearch: any PlaceSearching
    /// `-ZephyrBuildRoute`'s points, for the route picker to open the builder on.
    var routeBuilderLaunch: RouteBuilderLaunch?
    let isMock: Bool

    var selectedTab: AppTab = .today
    /// The session shown in detail (pushed on iPhone, in the detail column on the Mac).
    var openSessionID: String?
    private(set) var ride: RideViewModel?
    /// Zephyr Ride: the ride on the big screen, and a workout waiting to be matched to a route.
    var zephyrRide: ZephyrRideSession?
    var zephyrRideWorkout: (template: WorkoutTemplate, session: PlannedSession?)?
    var opensZephyrRideWorkout = false
    /// The pace partner picked for the next ride: one of your zones' partners for a route or free ride, or the steady
    /// session's target instead of ERG.
    var zephyrRidePartner: PacePartner?
    /// A Zephyr Ride in progress, written as it goes; one found at launch was interrupted and waits for the rider's choice.
    @ObservationIgnored let checkpoints: any RideCheckpointStoring
    var unfinishedRide: RideCheckpoint?
    /// What the plan changed because of the last ride saved, for its summary.
    private(set) var lastRideChanges: [ReplanChange] = []
    /// Power bests the last ride set against every earlier ride.
    private(set) var lastRideRecords: [PowerRecord] = []
    /// The XP, level-up and badges the last ride earned.
    private(set) var lastRideProgress: ProgressMoment?
    /// The iPhone remote: the Mac hosts its ride on the local network, the phone finds it and drives it.
    let rideRemoteHost = RideRemoteHost()
    let rideRemoteClient = RideRemoteClient()
    /// The Mac's ride on the iPhone's lock screen and Dynamic Island.
    @ObservationIgnored let companionActivity = CompanionActivity()
    var showsRideRemote = false
    /// The Mac's ride the companion last came up for, so closing it keeps it closed for that ride.
    @ObservationIgnored var companionRideShown: String?
    private(set) var strength: StrengthSessionTarget?
    var showsOnboarding = false
    var showsSignIn = false
    /// A sample plan the rider chose to start: onboarding begins from its focus and hours.
    private(set) var pendingSample: (focus: TrainingFocus, hours: Double)?
    @ObservationIgnored private var shownSignedIn: Bool?
    private(set) var toast: String?
    /// How long local changes settle before they sync.
    @ObservationIgnored var autoSyncDelay: Duration = .seconds(5)
    /// Waits out the settle time; tests swap in a gate they open by hand, so nothing depends on timing.
    @ObservationIgnored var settle: @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    /// The pending debounced sync, awaited by tests.
    @ObservationIgnored private(set) var autoSync: Task<Void, Never>?
    @ObservationIgnored private var started = false

    struct StrengthSessionTarget: Identifiable, Equatable {
        var id: String { session?.id ?? template.id }
        var session: PlannedSession?
        var template: StrengthSessionTemplate
    }

    init(catalog: CatalogStore, training: TrainingStore, connections: ConnectionsStore, weather: WeatherStore,
         account: AccountStore, trainer: any TrainerControlling, isMock: Bool,
         checkpoints: (any RideCheckpointStoring)? = nil, importedRoutes: ImportedRouteStore? = nil) {
        self.checkpoints = checkpoints ?? MemoryRideCheckpointStore()
        self.catalog = catalog
        self.training = training
        self.connections = connections
        self.weather = weather
        self.account = account
        health = HealthStore(source: isMock ? MockHealthSource() : HealthStore.liveSource(), training: training,
                             defaults: isMock ? nil : .standard, enabled: isMock ? LaunchOptions.health : nil)
        self.trainer = trainer
        self.isMock = isMock
        self.importedRoutes = importedRoutes ?? (isMock ? .mock() : .live())
        placeSearch = isMock ? MockPlaceSearch() : MapKitPlaceSearch()
        shifters = HardwareShifters(defaults: isMock ? nil : .standard)
        shifters.perform = { [weak self] action in self?.performShifter(action) }
        training.onLocalChange = { [weak self] in self?.scheduleSync() }
        account.onSignedInChange = { [weak self] _ in self?.accountChanged() }
        catalog.onChange = { [weak training] in training?.catalogDidChange() }
        rideRemoteClient.rideChanged = { [weak self] id in self?.companionRideChanged(to: id) }
        rideRemoteClient.statusChanged = { [weak self] status in self?.companionActivity.show(status) }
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
            account: AccountStore(auth: auth, api: api, fitDirectory: AccountStore.livePendingFITDirectory),
            trainer: BluetoothTrainer(usesPowerMeter: ZephyrPreferences.usesPowerMeter),
            isMock: false, checkpoints: FileRideCheckpointStore())
    }

    /// Fixture rider with four months of history, mock providers, weather, trainer and sign-in.
    static func mock(onboarded: Bool = true, signedIn: Bool = LaunchOptions.signedIn,
                     transport: any HTTPTransport = OfflineTransport(), fitDirectory: URL? = nil,
                     checkpoints: (any RideCheckpointStoring)? = nil) -> AppSession {
        let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.invalid")!, transport: transport) { "mock-token" }
        guard let mockCatalog = MockCatalog.catalog else {
            fatalError("The mock needs worker/catalog/catalog.json, not at \(MockCatalog.repositoryCopy.path): pass -ZephyrMockCatalog")
        }
        let catalog = CatalogStore(api: api, cacheURL: nil, cached: mockCatalog)
        let training = TrainingStore(store: MemoryLocalStore(mockSnapshot(onboarded: onboarded)))
        let providers: [ProviderConnection] = [
            MockConnection(.strava, connected: true, activities: [mockStravaRide()]),
            MockConnection(.garmin, connected: true),
            MockConnection(.zwift, connected: false)
        ]
        let session = AppSession(
            catalog: catalog,
            training: training,
            connections: ConnectionsStore(providers: providers, training: training, zwiftDirectory: mockZwiftDirectory),
            weather: WeatherStore(provider: MockWeatherProvider(), location: MockLocation()),
            account: AccountStore(auth: MockAccountAuth(signedIn: signedIn), api: api, syncDefaults: nil,
                                  fitDirectory: fitDirectory),
            trainer: MockTrainer(connected: LaunchOptions.mockSensors, sensors: LaunchOptions.mockSensors),
            isMock: true, checkpoints: checkpoints)
        session.account.readSession()
        session.accountChanged()
        return session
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
        let routes = ["polder-ring", "harbour-crit", "beech-hills", "alpe-dhuez"].compactMap(RouteLibrary.route(id:))
        var activities = Fixtures.zephyrRouteRides(Fixtures.activities(), routes: routes)
        // The fixture import ride arrives through the mock Strava connection instead.
        activities.removeAll { Calendar.training.isDateInToday($0.startDate) }
        return LocalSnapshot(profile: Fixtures.athlete, onboarded: onboarded,
                             plan: onboarded ? Fixtures.planHistory(activities: activities) : nil,
                             activities: onboarded ? activities : [], changes: [:])
    }

    // MARK: - Lifecycle

    func start() async {
        shifters.start()
        if let tab = LaunchOptions.tab { selectedTab = tab }
        if LaunchOptions.openSession == "today" { openSessionID = training.todaysSessions.first?.id }
        await catalog.refresh()
        await account.load()
        accountChanged()
        await offerUnfinishedRide()
        await launchRideFromOptions()
        if let pick = LaunchOptions.event { await launchEvent(pick) }
        if isSignedIn {
            async let weatherRefresh: Void = weather.refresh()
            async let statuses: Void = connections.refreshStatuses()
            async let healthRefresh: Void = health.refresh()
            _ = await (weatherRefresh, statuses, healthRefresh)
        }
        if let action = LaunchOptions.action { await handle(action) }
        await account.sync(training)
        if isSignedIn { connections.syncZwiftFolder() }
        started = true
    }

    /// `-ZephyrRoute` and `-ZephyrImportGPX` ride straight away.
    private func launchRideFromOptions() async {
        if let id = LaunchOptions.route {
            if id == "workout" {
                await launchRide(on: nil)
            } else if let route = id == FreeRide.routeID ? Self.freeRideStart.route : RouteLibrary.route(id: id) {
                await launchRide(on: route)
            }
        }
        if let gpx = LaunchOptions.importGPX {
            select(.zephyrRide)
            if let route = await importedRoutes.importGPX(from: gpx) { await launchRide(on: route) }
        }
        if let launch = LaunchOptions.buildRoute {
            select(.zephyrRide)
            routeBuilderLaunch = launch
        }
    }

    /// Builds a route drawn in the route builder into its island, riding it once built for `-ZephyrBuildRoute … build`.
    func buildRoute(_ track: GPXTrack, plan: DrawnRoute.Plan? = nil, replacing: String? = nil, rideWhenBuilt: Bool = false) async {
        let route = await importedRoutes.build(track, name: nil, plan: plan, replacing: replacing)
        if rideWhenBuilt, let route { await launchRide(on: route) }
    }

    /// Back in the foreground: pick up what other devices changed meanwhile.
    func didBecomeActive() async {
        guard started else { return }
        await health.refresh()
        if let last = account.lastSync, Date.now.timeIntervalSince(last) < 30 { return }
        await account.sync(training)
    }

    /// Debounced: a burst of edits (a swap, then a variant) syncs once.
    func scheduleSync() {
        guard account.isSignedIn else { return }
        autoSync?.cancel()
        autoSync = Task { [weak self, autoSyncDelay, settle] in
            await settle(autoSyncDelay)
            guard !Task.isCancelled, let self else { return }
            await account.sync(training)
        }
    }

    func handleOpenURL(_ url: URL) async {
        await connections.handleCallback(url)
    }

    // MARK: - Actions

    func handle(_ action: ZephyrAction) async {
        guard isSignedIn || !action.isPersonal else { return showsSignIn = true }
        await run(action)
        if let message = connections.message {
            show(message)
            connections.dismissMessage()
        }
        if isSignedIn { connections.syncZwiftFolder() }
    }

    private func run(_ action: ZephyrAction) async {
        switch action {
        case .startRide:
            rideSession(training.todaysSessions.first { $0.kind.isRide })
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
    }

    func perform(_ action: ZephyrAction) {
        Task { await handle(action) }
    }

    func openSession(_ id: String?) { openSessionID = id }

    func select(_ tab: AppTab) { selectedTab = tab }

    // MARK: - Access

    /// Signed out, Zephyr is read only: sample plans and the catalog. Everything personal needs an account.
    var isSignedIn: Bool { account.isSignedIn }

    /// Signing in shows the rider's own tabs (onboarding first, if there's no plan yet); signing out returns to browsing.
    func accountChanged() {
        // Sample Plans is in both shells, so only an actual sign-in (not launch) moves the rider to Today.
        let justSignedIn = shownSignedIn == false && isSignedIn
        shownSignedIn = isSignedIn
        if isSignedIn {
            showsOnboarding = !training.onboarded || LaunchOptions.forceOnboarding || pendingSample != nil
            if justSignedIn || !AppTab.tabs(signedIn: true).contains(selectedTab) { selectedTab = .today }
        } else {
            showsOnboarding = false
            if !AppTab.tabs(signedIn: false).contains(selectedTab) { selectedTab = .samplePlans }
        }
    }

    /// Start from a sample plan: sign in first if needed, then onboarding with its focus and hours.
    func startSamplePlan(focus: TrainingFocus, hours: Double) {
        pendingSample = (focus, hours)
        if isSignedIn { showsOnboarding = true } else { showsSignIn = true }
    }

    /// Where onboarding starts: a chosen sample plan's focus and hours, or the defaults.
    var onboardingSeed: AthleteProfile {
        var profile = training.onboarded ? training.profile : AthleteProfile()
        if let pendingSample {
            profile.focus = pendingSample.focus
            profile.weeklyHours = pendingSample.hours
        }
        return profile
    }

    /// Starts an indoor ride for a planned session, or a free endurance ride when there's none.
    func startRide(_ session: PlannedSession?) {
        guard let template = session.flatMap({ WorkoutLibrary.template(id: $0.kind.templateID) })
            ?? WorkoutLibrary.template(id: "end-60") ?? WorkoutLibrary.all.first else { return }
        startRide(template: template, session: session)
    }

    /// Any library workout, planned or not.
    func startRide(template: WorkoutTemplate, session: PlannedSession? = nil) {
        guard isSignedIn else { return showsSignIn = true }
        let ride = RideViewModel(session: session, template: template, ftp: training.ftp, profile: training.profile, trainer: trainer)
        ride.onFinish = { [weak self] activity in self?.finishRide(activity) }
        ride.onAcceptFTP = { [weak self] ftp in self?.setFTP(ftp) }
        self.ride = ride
    }

    func closeRide() {
        ride?.discard()
        ride = nil
    }

    func finishRide(_ activity: Activity) {
        account.queueFIT(for: activity)
        let before = training.lastChanges
        let progressBefore = training.progression
        _ = training.addActivities([activity])
        lastRideProgress = training.progression.moment(since: progressBefore, activityID: activity.id)
        if let ride = zephyrRide, ride.savedActivity?.id == activity.id {
            ride.gallery.keep(for: activity.id)
            if let progress = lastRideProgress { ride.galleryProgress(progress) }
        }
        lastRideChanges = training.lastChanges != before ? training.lastChanges : []
        lastRideRecords = TrainingSummary.records(training.activities.filter { $0.id == activity.id || $0.endDate <= activity.startDate },
                                                  since: activity.startDate)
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
        guard isSignedIn else { return showsSignIn = true }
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
        pendingSample = nil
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
