// Domain/AppSession.swift
// Zephyr
//
// One rider's stores and the navigation they share; menus, the Edge remote and `-ZephyrAction` go through `handle(_:)`.
// On a Mac shared by several riders, `Riders` keeps one session for the rider riding and swaps it on a switch.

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
    let location: any LocationProviding
    let account: AccountStore
    /// HRV, resting HR and sleep from Health on iPhone (fixtures in the mock), once the rider opts in.
    let health: HealthStore
    /// Plan in your calendar: planned sessions in a calendar of Zephyr's own, in memory in the mock.
    let calendarSync: CalendarSyncStore
    let reminders: any RatingReminding
    @ObservationIgnored let trainer: any TrainerControlling
    /// Game controllers, remotes and Zwift's controllers shifting and marking laps in a ride.
    let shifters: HardwareShifters
    /// The Mac's smart fan, driven through a ride by this rider's mode and curves.
    let fan: FanStore
    /// GPX routes built into islands of their own.
    let importedRoutes: ImportedRouteStore
    /// "Shape your training": the rider's nudges being edited and what applying them changed.
    let shaping = ShapeTrainingModel()
    /// Finds places for the route builder's map: MapKit on the device, fixed places in the mock.
    @ObservationIgnored let placeSearch: any PlaceSearching
    /// `-ZephyrBuildRoute`'s points, for the route picker to open the builder on.
    var routeBuilderLaunch: RouteBuilderLaunch?
    let isMock: Bool
    /// The mock rider's backend in JavaScriptCore, for tests that set up plans no op makes; nil outside the mock.
    @ObservationIgnored var mockBackend: MockBackendTransport?
    /// Anonymous usage data, behind the rider's consent; captured from `handle(_:)` and the functions below, never views.
    @ObservationIgnored let telemetry: any Telemetry
    /// Whose session this is on a Mac shared by several riders; nil before anyone has signed in.
    let rider: Rider?
    /// This rider's own settings (trainer feel, HUD, sync cursors); the Mac's own live in `.standard`.
    @ObservationIgnored let preferences: UserDefaults
    /// Set by `Riders`: signing out removes this rider's data and moves on to another rider.
    @ObservationIgnored var onSignOut: (() async -> Void)?
    /// This rider's folder for ride galleries; nil (nobody signed in, or a lone session) keeps the Mac's.
    @ObservationIgnored let galleryRoot: URL?
    /// The sign-in sheet is adding another rider beside this one.
    var addingRider = false
    /// Other riders are signed in on this Mac too, so the companion names who rides.
    @ObservationIgnored var sharesMacWithRiders = false

    var selectedTab: AppTab = .today { didSet { if selectedTab != oldValue { telemetry.screen(selectedTab.rawValue) } } }
    /// The session shown in detail (pushed on iPhone, in the detail column on the Mac).
    var openSessionID: String? { didSet { if openSessionID != nil, openSessionID != oldValue { telemetry.screen("session") } } }
    /// A workout, ride or route opened from a link (the assistant's cards), shown in a sheet over the screen.
    var openedLink: ZephyrLink?
    /// A workout file opened with Zephyr from Finder or Files, or shared to it, in its import preview.
    var openedWorkoutFile: WorkoutImportModel?
    private(set) var ride: RideViewModel?
    /// Zephyr Ride: the ride on the big screen, and a workout waiting to be matched to a route.
    var zephyrRide: ZephyrRideSession?
    /// A ride waiting on its route's room being measured, the loading card showing meanwhile.
    var zephyrRideStarting: ZephyrRideStart?
    @ObservationIgnored var startsZephyrRideWhenReady = false
    /// Where this rider's last free ride ended.
    let freeRideMemory: FreeRideMemory
    var zephyrRideWorkout: (template: WorkoutTemplate, session: PlannedSession?)?
    var opensZephyrRideWorkout = false
    /// A Zephyr Ride in progress, written as it goes; one found at launch was interrupted and waits for the rider's choice.
    @ObservationIgnored let checkpoints: any RideCheckpointStoring
    var unfinishedRide: RideCheckpoint?
    /// What the plan changed because of the last ride saved, for its summary.
    private(set) var lastRideChanges: [String] = []
    /// The finished ride going up; tests wait on it.
    @ObservationIgnored private(set) var rideUpload: Task<Void, Never>?
    /// Power bests the last ride set against every earlier ride.
    private(set) var lastRideRecords: [PowerRecord] = []
    /// The XP, level-up and badges the last ride earned.
    private(set) var lastRideProgress: ProgressMoment?
    /// Where the last ride's upload stands, for its summary.
    private(set) var lastRideUpload = RideUploadState.sending
    /// Who rides on Aeolia now, for Zephyr Ride's lobby.
    let worldLobby = WorldLobbyStore()
    /// The week's community challenges, for the lobby and the iPhone's Today.
    let worldChallenges = WorldChallengesStore()
    /// The iPhone remote: the Mac hosts its ride on the local network, the phone finds it and drives it.
    let rideRemoteHost = RideRemoteHost()
    let rideRemoteClient = RideRemoteClient()
    /// The Mac's ride on the iPhone's lock screen and Dynamic Island.
    @ObservationIgnored let companionActivity = CompanionActivity()
    var showsRideRemote = false
    @ObservationIgnored var macIsAwake = true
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
    #if os(macOS)
    /// The rider's Claude accounts and assistant, made the first time something asks.
    var assistant: AssistantController {
        if let assistantStorage { return assistantStorage }
        let made = makeAssistant()
        made.app = self
        assistantStorage = made
        return made
    }
    @ObservationIgnored private var assistantStorage: AssistantController?
    var madeAssistant: AssistantController? { assistantStorage }

    /// Another rider takes the Mac: this rider's chats stop and their tool server closes.
    func stopAssistant() {
        assistantStorage?.shutDown()
    }
    @ObservationIgnored private let makeAssistant: () -> AssistantController
    #endif

    struct StrengthSessionTarget: Identifiable, Equatable {
        var id: String { session?.id ?? template.id }
        var session: PlannedSession?
        var template: StrengthSessionTemplate
    }

    init(catalog: CatalogStore, training: TrainingStore, connections: ConnectionsStore, location: any LocationProviding,
         account: AccountStore, trainer: any TrainerControlling, isMock: Bool,
         checkpoints: (any RideCheckpointStoring)? = nil, importedRoutes: ImportedRouteStore? = nil,
         rider: Rider? = nil, preferences: UserDefaults? = nil, shifters: HardwareShifters? = nil,
         placeSearch: (any PlaceSearching)? = nil, galleryRoot: URL? = nil, calendar: (any PlanCalendarWriting)? = nil,
         claudeAccount: Bool = LaunchOptions.claudeAccount, claudeRoot: URL? = nil,
         fan: (any FanControlling)? = nil, reminders: (any RatingReminding)? = nil, telemetry: (any Telemetry)? = nil) {
        #if os(macOS)
        // The rider's own Claude folder: their accounts, CLI config and chats go with them.
        makeAssistant = {
            isMock ? .mock(signedIn: claudeAccount) : AssistantController(root: AssistantController.root(for: claudeRoot), isMock: false,
                                                                          defaults: preferences ?? .standard)
        }
        #endif
        self.rider = rider
        self.galleryRoot = galleryRoot
        self.preferences = preferences ?? .standard
        self.checkpoints = checkpoints ?? MemoryRideCheckpointStore()
        self.catalog = catalog
        self.training = training
        self.connections = connections
        self.location = location
        self.account = account
        health = HealthStore(source: isMock ? MockHealthSource() : HealthStore.liveSource(), training: training,
                             defaults: isMock ? nil : preferences ?? .standard, enabled: isMock ? LaunchOptions.health : nil)
        let riderName = rider.map { $0.profile.firstName ?? $0.profile.displayName }
        calendarSync = isMock ? Self.mockCalendarSync(calendar, training: training, owner: rider?.id, riderName: riderName)
            : CalendarSyncStore(calendar: calendar ?? EventKitPlanCalendar(defaults: preferences ?? .standard, owner: rider?.id),
                                training: training, defaults: preferences ?? .standard, owner: rider?.id, riderName: riderName)
        self.trainer = trainer
        self.isMock = isMock
        // The mock never sends: its sessions get a client with nowhere to send to.
        self.telemetry = telemetry ?? TelemetryClient.off()
        self.reminders = reminders ?? (isMock ? MockRatingReminders() : NotificationRatingReminders.shared)
        self.importedRoutes = importedRoutes ?? (isMock ? .mock() : .live())
        self.placeSearch = placeSearch ?? (isMock ? MockPlaceSearch() : MapKitPlaceSearch())
        self.fan = FanStore(device: fan ?? (isMock ? MockFan(connected: LaunchOptions.mockSensors) : BluetoothFan()),
                            defaults: isMock && preferences == nil ? nil : self.preferences)
        self.shifters = shifters ?? HardwareShifters(defaults: isMock ? nil : .standard)
        self.freeRideMemory = FreeRideMemory(defaults: isMock && preferences == nil ? nil : self.preferences)
        self.shifters.perform = { [weak self] action in self?.performShifter(action) }
        training.api = account.pushAPI
        training.canAsk = { [weak account] in account?.isSignedIn == true }
        training.onNotice = { [weak self] message in self?.show(message) }
        training.onChange = { [weak self] in self?.scheduleSync() }
        #if os(macOS)
        // Routes are ridden on the Mac only, so only Macs share them.
        account.routes = self.importedRoutes
        self.importedRoutes.onChange = { [weak self] in self?.scheduleSync() }
        #endif
        account.onSignedInChange = { [weak self] _ in self?.accountChanged() }
        rideRemoteClient.rideChanged = { [weak self] id in self?.companionRideChanged(to: id) }
        rideRemoteClient.statusChanged = { [weak self] status in self?.companionActivity.show(status) }
        companionActivity.onPushToken = { [weak self] token in self?.companionPushTokenIssued(token) }
        rideRemoteClient.accountID = { [weak account] in account?.auth.accountID }
        trainer.usePreferences(self.preferences)
        trainer.onDeviceChange = { [weak self] change in self?.trainerDeviceChanged(change) }
        wireTelemetryErrors()
    }

    // MARK: - Lifecycle

    /// `launch` is the app's first session: it also runs the launch flags. A rider switched to later only loads.
    func start(launch: Bool = true) async {
        // ZephyrKit's RouteBook stays empty until the engine's library is installed (routes built on first read).
        EngineRoutes.install()
        reminders.onOpen = { [weak self] url in Task { await self?.handleOpenURL(url) } }
        shifters.start()
        fan.device.reconnectRemembered()
        if launch { reconnectRememberedDevices() }
        if launch, let tab = LaunchOptions.tab { selectedTab = tab }
        if launch, LaunchOptions.openSession == "today" { openSessionID = training.todaysSessions.first?.id }
        await catalog.refresh()
        await account.load()
        accountChanged()
        await refreshEvents()
        // A rider whose session went (or gave way to another's) signs in again to carry on.
        if rider != nil, !isSignedIn { showsSignIn = true }
        await offerUnfinishedRide()
        if launch {
            await launchRideFromOptions()
            if let pick = LaunchOptions.event { await launchEvent(pick) }
        }
        if isSignedIn {
            async let statuses: Void = connections.refreshStatuses()
            async let healthRefresh: Void = health.refresh()
            _ = await (statuses, healthRefresh)
        }
        calendarSync.observePlan()
        await calendarSync.sync()
        if launch, let action = LaunchOptions.action { await handle(action) }
        await account.sync(training)
        await keepDestinationsInStep()
        started = true
    }

    /// `-ZephyrRoute` and `-ZephyrImportGPX` ride straight away.
    private func launchRideFromOptions() async {
        if LaunchOptions.pacer != nil || LaunchOptions.route != nil {
            // The library is built off the main thread at launch; looking a route up before then would build it here.
            await RouteWarmUp.shared.ready()
        }
        if let pick = LaunchOptions.pacer, let pacer = pacers().first(where: { $0.matches(pick) }),
           let route = EngineRoutes.route(id: pacer.routeID) {
            await launchRide(on: route, pacer: pacer)
        } else if let id = LaunchOptions.route {
            if id == "workout" {
                await launchRide(on: nil)
            } else if let route = id == EngineFreeRide.routeID ? Self.freeRideStart.route : EngineRoutes.route(id: id) {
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
    func buildRoute(_ drawing: RouteBuilderModel, replacing: String? = nil, rideWhenBuilt: Bool = false) async {
        let route = await importedRoutes.build(drawing, replacing: replacing)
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
            await connections.syncZwiftFolder()
        }
    }

    func handleOpenURL(_ url: URL) async {
        // zephyr://session/…, /workout/…, /route/… from the assistant's answers; everything else is an OAuth callback.
        if let link = ZephyrLink(url: url) { return open(link) }
        if url.isFileURL { return await openWorkoutFile(url) }
        await connections.handleCallback(url)
    }

    // MARK: - Actions

    func handle(_ action: ZephyrAction) async {
        guard isSignedIn || !action.isPersonal else { return showsSignIn = true }
        telemetry.capture(.actionPerformed(action: action.rawValue))
        await run(action)
        if let message = connections.message {
            show(message)
            connections.dismissMessage()
        }
        // Muting the ride leaves the plan alone.
        if action != .toggleRideSound { await keepDestinationsInStep() }
    }

    /// The Zwift folder follows the plan after anything that may have changed it; the backend sends connected
    /// destinations and calendars what changed itself.
    private func keepDestinationsInStep() async {
        guard isSignedIn else { return }
        await connections.syncZwiftFolder()
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func run(_ action: ZephyrAction) async {
        switch action {
        case .startRide:
            rideSession(training.todaysSessions.first { $0.kind.isRide })
        case .startStrength:
            startStrength(training.todaysSessions.first { $0.kind.isStrength })
        case .replanTired:
            guard await training.ask(.ease) != nil else { return }
            show("Eased the next days. Your form comes first.")
        case .applyNudges, .clearNudges:
            await reshape(clearing: action == .clearNudges)
        case .shuffleToday:
            await shuffleToday()
        case .importActivities:
            await connections.importActivities()
        case .syncNow:
            await account.sync(training)
            await connections.sendUpcomingWorkouts()
        case .sendWorkouts:
            await connections.sendUpcomingWorkouts()
        case .refreshWeather:
            await training.refresh()
        case .signOut:
            if let onSignOut { await onSignOut() } else { await account.signOut() }
        case .toggleAssistant:
            #if os(macOS)
            assistant.togglePanel()
            #endif
        case .toggleRideSound:
            zephyrRide?.conditions.toggleMute()
        }
    }

    /// Nudges re-plan from today, like a settings change.
    private func reshape(clearing: Bool) async {
        let applied = clearing ? await shaping.clear(training) : await shaping.apply(to: training)
        guard applied else { return }
        show(clearing ? "Your plan is back to its focus." : "Reshaped your plan from today.")
    }

    func perform(_ action: ZephyrAction) {
        Task { await handle(action) }
    }

    func openSession(_ id: String?) { openSessionID = id }

    func signInDismissed() { addingRider = false }

    func select(_ tab: AppTab) { selectedTab = tab }

    /// Settings scrolls to this section when it next shows, then clears it.
    var settingsFocus: SettingsFocus?

    /// From the readiness card's Health chips on the Mac: its Settings window opens at Health.
    func showHealthSettings() { settingsFocus = .health }

    func settingsFocusShown() { settingsFocus = nil }

    // MARK: - Access

    /// Signed out, Zephyr is read only: sample plans and the catalog. Everything personal needs an account.
    var isSignedIn: Bool { account.isSignedIn }

    /// Signing in shows the rider's own tabs (onboarding first, if there's no plan yet); signing out returns to browsing.
    func accountChanged() {
        // Sample Plans is in both shells, so only an actual sign-in (not launch) moves the rider to Today.
        let justSignedIn = shownSignedIn == false && isSignedIn
        shownSignedIn = isSignedIn
        if justSignedIn { telemetry.capture(.signedIn) }
        if isSignedIn {
            showsOnboarding = !training.onboarded || LaunchOptions.forceOnboarding || pendingSample != nil
            if justSignedIn || !AppTab.tabs(signedIn: true).contains(selectedTab) { selectedTab = .today }
        } else {
            showsOnboarding = false
            if !AppTab.tabs(signedIn: false).contains(selectedTab) { selectedTab = .samplePlans }
        }
        updateRideRemoteHosting()
    }

    /// Start from a sample plan: sign in first if needed, then onboarding with its focus and hours.
    func startSamplePlan(focus: TrainingFocus, hours: Double) {
        pendingSample = (focus, hours)
        if isSignedIn { showsOnboarding = true } else { showsSignIn = true }
    }

    /// Starts an indoor ride for a planned session, or the ride the backend offers with nothing planned.
    func startRide(_ session: PlannedSession?) {
        guard let template = session.flatMap({ WorkoutLibrary.template(id: $0.kind.templateID) })
            ?? training.todayAnswer?.unplanned.flatMap({ WorkoutLibrary.template(id: $0.rideTemplateId) }) else { return }
        startRide(template: template, session: session)
    }

    /// Any library workout, planned or not.
    func startRide(template: WorkoutTemplate, session: PlannedSession? = nil) {
        guard isSignedIn else { return showsSignIn = true }
        let ride = RideViewModel(session: session, template: template, ftp: training.ftp, profile: training.profile, trainer: trainer)
        ride.onFinish = { [weak self] activity, fit in self?.finishRide(activity, fit: fit) }
        ride.onStart = { [weak self] in self?.rideStarted(kind: .indoor, planned: session != nil) }
        ride.onAcceptFTP = { [weak self] ftp in Task { await self?.setFTP(ftp) } }
        ride.onAcceptThresholdHR = { [weak self] bpm in Task { await self?.training.updateProfile { $0.thresholdHeartRateOverride = bpm } } }
        self.ride = ride
    }

    func closeRide() {
        if let ride { rideClosedUnsaved(ride) }
        ride?.discard()
        ride = nil
    }

    /// Kept here at once, so the summary shows offline; the backend scores it and replans behind it (`rideUpload`).
    func finishRide(_ activity: Activity, fit: Data?) {
        rideEnded(kind: telemetryKind(of: activity), saved: true, seconds: activity.durationSec)
        account.queueFIT(fit, for: activity)
        training.keepLocally(activity)
        lastRideChanges = []
        lastRideProgress = nil
        let ride = zephyrRide.flatMap { $0.savedActivity?.id == activity.id ? $0 : nil }
        ride?.gallery.keep(for: activity.id)
        // XP, levels, badges and the session's verdict are the backend's answer to the upload; offline they come later.
        lastRideUpload = .sending
        rideUpload = Task {
            let before = training.lastChanges
            let sent = await training.send(.activity(activity))
            lastRideChanges = training.lastChanges != before ? training.lastChanges : []
            lastRideUpload = sent ? .saved : .waiting
            guard sent, let progress = training.rideProgress[activity.id] else { return }
            lastRideProgress = progress
            ride?.galleryProgress(progress)
        }
        lastRideRecords = TrainingSummary.records(training.activities.filter { $0.id == activity.id || $0.endDate <= activity.startDate },
                                                  since: activity.startDate)
        Haptics.play(.success)
        show("Ride saved. \(Int(activity.tss ?? 0)) TSS.")
    }

    func startStrength(_ session: PlannedSession?) {
        guard isSignedIn else { return showsSignIn = true }
        guard let template = session.flatMap({ StrengthLibrary.session(id: $0.kind.templateID) })
            ?? training.todayAnswer?.unplanned?.strengthTemplateId.flatMap({ StrengthLibrary.session(id: $0) })
        else { return }
        strength = StrengthSessionTarget(session: session, template: template)
    }

    func closeStrength() { strength = nil }

    func logStrength(_ log: StrengthLog) async {
        let activity = await training.logStrength(log, sessionID: strength?.session?.id)
        telemetry.capture(.strengthLogged(planned: strength?.session != nil))
        if let reminder = RatingReminder.after(activity, finishedAt: training.now()) { reminders.schedule(reminder) }
        strength = nil
        Haptics.play(.success)
        show("Strength logged. \(Int(activity.tss ?? 0)) TSS.")
    }

    /// Builds the first plan; the area is optional, as on the web.
    func completeOnboarding(_ profile: AthleteProfile, area: TrainingArea? = nil) async {
        guard await training.completeOnboarding(profile, area: area) else { return }
        telemetry.capture(.onboardingCompleted(fromSample: pendingSample != nil))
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
