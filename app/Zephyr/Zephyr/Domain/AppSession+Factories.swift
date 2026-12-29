// Domain/AppSession+Factories.swift
// Zephyr
//
// Sessions for the live app, the mock and previews: each rider's stores over their own folder and defaults suite,
// beside what the Mac shares between riders (sign-in, catalog, trainer and shifters, weather, place search).

import Foundation
import ZephyrAuth
import ZephyrKit

/// What every rider on this Mac shares. The mock also keeps each fixture rider's data here between switches.
@MainActor
final class SharedDevice {
    let auth: any AccountAuthenticating
    /// The active account's API, for the catalog; each rider's session has its own.
    let api: ZephyrAPI
    let catalog: CatalogStore
    let trainer: any TrainerControlling
    let shifters: HardwareShifters
    let fan: any FanControlling
    let weather: WeatherStore
    let placeSearch: any PlaceSearching
    /// One per install, whoever rides: the consent and the anonymous id belong to the device, not a rider.
    let telemetry: TelemetryClient
    let isMock: Bool
    /// Mock riders' plans and rides, kept in memory for the run.
    var mockStores: [String: MemoryLocalStore] = [:]
    /// Mock riders' checkpoints live under this folder, one folder per rider.
    let mockCheckpointFolder: URL?

    init(auth: any AccountAuthenticating, api: ZephyrAPI, catalog: CatalogStore, trainer: any TrainerControlling,
         shifters: HardwareShifters, fan: any FanControlling, weather: WeatherStore, placeSearch: any PlaceSearching,
         telemetry: TelemetryClient = .off(), isMock: Bool, mockCheckpointFolder: URL? = nil) {
        self.auth = auth
        self.api = api
        self.catalog = catalog
        self.trainer = trainer
        self.shifters = shifters
        self.fan = fan
        self.weather = weather
        self.placeSearch = placeSearch
        self.telemetry = telemetry
        self.isMock = isMock
        self.mockCheckpointFolder = mockCheckpointFolder
    }

    static func live() -> SharedDevice {
        let auth = ClerkAccountAuth()
        let api = ZephyrAPI(baseURL: AppConfig.apiBaseURL) { [auth] in try await auth.token() }
        return SharedDevice(
            auth: auth, api: api, catalog: CatalogStore(api: api, cacheURL: CatalogStore.liveCacheURL),
            trainer: BluetoothTrainer(usesPowerMeter: ZephyrPreferences.usesPowerMeter()),
            shifters: HardwareShifters(defaults: .standard), fan: BluetoothFan(),
            weather: WeatherStore(provider: WeatherKitProvider(), location: CoreLocationProvider()),
            placeSearch: MapKitPlaceSearch(), telemetry: AppTelemetry.live(), isMock: false)
    }

    /// `riders` fixture accounts signed in (Sam, Alex, Robin), mock trainer, weather and places, no network.
    static func mock(signedIn: Bool = LaunchOptions.signedIn, riders: Int = LaunchOptions.riders,
                     transport: any HTTPTransport = OfflineTransport(), checkpointFolder: URL? = nil) -> SharedDevice {
        let api = ZephyrAPI(baseURL: AppSession.mockBaseURL, transport: transport) { "mock-token" }
        return SharedDevice(
            auth: MockAccountAuth(signedIn: signedIn, riders: riders), api: api, catalog: AppSession.mockCatalog(api: api),
            trainer: MockTrainer(connected: LaunchOptions.mockSensors, sensors: LaunchOptions.mockSensors),
            shifters: HardwareShifters(defaults: nil), fan: MockFan(connected: LaunchOptions.mockSensors),
            weather: WeatherStore(provider: MockWeatherProvider(), location: MockLocation()),
            placeSearch: MockPlaceSearch(), isMock: true, mockCheckpointFolder: checkpointFolder)
    }
}

extension AppSession {
    static let mockBaseURL = URL(string: "https://zephyr.invalid")!

    /// A rider's session on this Mac: their plan, rides, checkpoint, routes, waiting FIT files and settings under their
    /// own folder and suite. No rider (nobody signed in) keeps nothing: signed out, Zephyr is read only.
    static func live(rider: Rider?, device: SharedDevice) -> AppSession {
        let storage = rider.map(RiderStorage.live)
        let api = ZephyrAPI(baseURL: AppConfig.apiBaseURL) { [auth = device.auth, id = rider?.id] in try await auth.token(for: id) }
        let training = TrainingStore(store: storage?.directory.map { FileLocalStore(directory: $0) } ?? MemoryLocalStore())
        let providers: [ProviderConnection] = ProviderID.allCases.map { WorkerConnection($0, api: api) }
        let tiles = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zephyr/Tiles", isDirectory: true)
        return AppSession(
            catalog: device.catalog, training: training,
            connections: ConnectionsStore(providers: providers, training: training, zwiftDirectory: liveZwiftDirectory,
                                         defaults: storage?.defaults),
            weather: device.weather,
            account: AccountStore(auth: device.auth, api: api, syncDefaults: storage?.defaults,
                                  fitDirectory: storage?.subdirectory("PendingFIT"), riderID: rider?.id,
                                  followsActiveAccount: false),
            trainer: device.trainer, isMock: false,
            checkpoints: storage?.directory.map { FileRideCheckpointStore(directory: $0) },
            importedRoutes: ImportedRouteStore(directory: storage?.subdirectory("Routes"), tileCache: tiles,
                                               transport: URLSessionTransport()),
            rider: rider, preferences: storage?.defaults, shifters: device.shifters, placeSearch: device.placeSearch,
            galleryRoot: storage?.subdirectory("Ride Gallery"), claudeRoot: storage?.subdirectory("Claude"), fan: device.fan,
            telemetry: device.telemetry)
    }

    /// A fixture rider on the mock Mac: Sam with four months of history, Alex a lighter climber with six weeks,
    /// Robin not onboarded yet. Kept in memory for the run, so switching back finds what each rider did.
    static func mock(rider: Rider?, device: SharedDevice, fitDirectory: URL? = nil) -> AppSession {
        let api = ZephyrAPI(baseURL: mockBaseURL, transport: OfflineTransport()) { [auth = device.auth, id = rider?.id] in
            try await auth.token(for: id) ?? "mock-token"
        }
        let key = rider?.id ?? "guest"
        let store = device.mockStores[key] ?? MemoryLocalStore(mockSnapshot(for: rider?.id, onboarded: true))
        device.mockStores[key] = store
        let training = TrainingStore(store: store)
        let storage = rider.map { RiderStorage.mock($0) }
        let session = AppSession(
            catalog: device.catalog, training: training,
            connections: ConnectionsStore(providers: mockProviders(), training: training, zwiftDirectory: mockZwiftDirectory),
            weather: device.weather,
            account: AccountStore(auth: device.auth, api: api, syncDefaults: nil, fitDirectory: fitDirectory, riderID: rider?.id,
                                  followsActiveAccount: false),
            trainer: device.trainer, isMock: true,
            checkpoints: FileRideCheckpointStore.mock(rider: rider, folder: device.mockCheckpointFolder),
            importedRoutes: .mock(rider: rider), rider: rider, preferences: storage?.defaults,
            shifters: device.shifters, placeSearch: device.placeSearch, fan: device.fan, telemetry: device.telemetry)
        session.account.readSession()
        session.accountChanged()
        return session
    }

    /// Fixture rider with four months of history, mock providers, weather, trainer and sign-in. `telemetry` is for tests:
    /// the mock's own sends nothing.
    static func mock(onboarded: Bool = true, signedIn: Bool = LaunchOptions.signedIn,
                     transport: any HTTPTransport = OfflineTransport(), fitDirectory: URL? = nil,
                     checkpoints: (any RideCheckpointStoring)? = nil, calendar: MockPlanCalendar? = nil,
                     claudeAccount: Bool = LaunchOptions.claudeAccount, telemetry: (any Telemetry)? = nil) -> AppSession {
        let api = ZephyrAPI(baseURL: mockBaseURL, transport: transport) { "mock-token" }
        let catalog = mockCatalog(api: api)
        let training = TrainingStore(store: MemoryLocalStore(mockSnapshot(for: nil, onboarded: onboarded)))
        let session = AppSession(
            catalog: catalog,
            training: training,
            connections: ConnectionsStore(providers: mockProviders(), training: training, zwiftDirectory: mockZwiftDirectory),
            weather: WeatherStore(provider: MockWeatherProvider(), location: MockLocation()),
            account: AccountStore(auth: MockAccountAuth(signedIn: signedIn), api: api, syncDefaults: nil,
                                  fitDirectory: fitDirectory),
            trainer: MockTrainer(connected: LaunchOptions.mockSensors, sensors: LaunchOptions.mockSensors),
            isMock: true, checkpoints: checkpoints, calendar: calendar, claudeAccount: claudeAccount, telemetry: telemetry)
        session.account.readSession()
        session.accountChanged()
        return session
    }

    /// `-ZephyrCalendar YES` starts it on, `denied` with access refused; never the rider's calendars.
    static func mockCalendarSync(_ calendar: (any PlanCalendarWriting)?, training: TrainingStore, owner: String?,
                                 riderName: String? = nil) -> CalendarSyncStore {
        let option = LaunchOptions.calendar?.lowercased()
        let access: PlanCalendarAccess = option == "denied" ? .denied : option == "yes" ? .granted : .notDetermined
        return CalendarSyncStore(calendar: calendar ?? MockPlanCalendar(access: access), training: training, defaults: nil,
                                 owner: owner, riderName: riderName, enabled: calendar == nil && access == .granted)
    }

    static func preview(onboarded: Bool = true, calendar: MockPlanCalendar? = nil, claudeAccount: Bool = true) -> AppSession {
        let session = mock(onboarded: onboarded, signedIn: true, calendar: calendar, claudeAccount: claudeAccount)
        session.weather.loadForPreview(Fixtures.forecast(), place: "Utrecht")
        return session
    }

    static func mockCatalog(api: ZephyrAPI) -> CatalogStore {
        guard let mockCatalog = MockCatalog.catalog else {
            fatalError("The mock needs engine/catalog/catalog.json, not at \(MockCatalog.repositoryCopy.path): pass -ZephyrMockCatalog")
        }
        return CatalogStore(api: api, cacheURL: nil, cached: mockCatalog)
    }

    private static func mockProviders() -> [ProviderConnection] {
        [
            MockConnection(.strava, connected: true, activities: [mockStravaRide()]),
            MockConnection(.garmin, connected: true),
            MockConnection(.zwift, connected: false),
            MockConnection(.intervals, connected: false)
        ]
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

    /// Sam (and anyone else) is the fixture athlete; Alex a lighter climber with six weeks of it; Robin hasn't onboarded.
    static func mockSnapshot(for riderID: String?, onboarded: Bool) -> LocalSnapshot {
        // Route ids only: building the routes here would build the whole island on the main thread before the window shows.
        var activities = Fixtures.zephyrRouteRides(Fixtures.activities(), routeIDs: ["polder-ring", "harbour-crit", "beech-hills", "alpe-dhuez"])
        // The fixture import ride arrives through the mock Strava connection instead.
        activities.removeAll { Calendar.training.isDateInToday($0.startDate) }
        var profile = Fixtures.athlete
        var onboarded = onboarded
        switch riderID {
        case "mock-alex":
            profile.name = "Alex"
            profile.focus = .climbing
            profile.weightKg = 62
            profile.weeklyHours = 7
            profile.ftpOverride = 262
            let cutoff = Date.now.addingTimeInterval(-42 * 86_400)
            activities = activities.filter { $0.startDate > cutoff }.map { var ride = $0; ride.id = "alex-" + ride.id; return ride }
        case "mock-robin":
            profile = AthleteProfile()
            profile.name = "Robin"
            onboarded = false
        default:
            break
        }
        return LocalSnapshot(profile: profile, onboarded: onboarded,
                             plan: onboarded ? Fixtures.planHistory(activities: activities) : nil,
                             activities: onboarded ? activities : [], changes: [:])
    }
}
