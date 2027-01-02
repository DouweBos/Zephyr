// Ride/AppSession+ZephyrRide.swift
// Zephyr
//
// Starting and ending Zephyr Ride from anywhere: a route on its own, or a workout matched to one.

import Foundation
import ZephyrKit

extension AppSession {
    /// The world's clock, weather and sound as this rider left them, over the hour of the backend's forecast for the area.
    var rideConditions: RideConditions {
        RideConditions(forecast: AtmosphereDirector.hour(of: training.todayAnswer?.forecast ?? [], at: .now), defaults: preferences,
                       startsMuted: UserDefaults.standard.bool(forKey: ZephyrPreferences.Key.ridesStartMuted))
    }

    /// From a workout's detail or today's session: Zephyr Ride opens on the route matched to that workout, ready to start.
    func openZephyrRide(template: WorkoutTemplate, session: PlannedSession? = nil) {
        zephyrRideWorkout = (template, session)
        opensZephyrRideWorkout = true
        select(.zephyrRide)
    }

    /// Whether the route picker should go straight to the waiting workout's route, once.
    func takeZephyrRideWorkoutToOpen() -> Bool {
        defer { opensZephyrRideWorkout = false }
        return opensZephyrRideWorkout && zephyrRideWorkout != nil
    }

    func clearZephyrRideWorkout() { zephyrRideWorkout = nil }

    /// The pacer ladder for this rider, each pacer's zone from their FTP and weight, the one nearest a steady session's
    /// target marked suggested.
    func pacers(for template: WorkoutTemplate? = nil) -> [Pacer] {
        let kg = training.profile.weightKg
        return Pacer.ladder(ftp: training.ftp, kg: kg, steadyTarget: template.flatMap { Pacer.steadyTarget($0, ftp: training.ftp, kg: kg) })
    }

    /// The pacer a steady recovery or endurance session can be ridden with; an interval session has none.
    func pacer(for template: WorkoutTemplate) -> Pacer? { pacers(for: template).first { $0.suggested } }

    /// Starts in `pacer`'s group on their route, where they are right now; a steady session rides along on the road.
    func rideWithPacer(_ pacer: Pacer, template: WorkoutTemplate? = nil, session: PlannedSession? = nil) async {
        guard let route = EngineRoutes.route(id: pacer.routeID) else { return }
        let workout = template.map {
            RouteWorkout(steps: $0.steps(for: .indoor), ftp: training.ftp, physics: ridePhysics, route: route, startM: 0)
        }
        select(.zephyrRide)
        guard await readyToRide(route, title: pacer.name) else { return }
        startZephyrRide(route: route, workout: workout, template: template, session: session, pacer: pacer)
    }

    /// A planned ride: in the world where the world renders (on its best route), otherwise the indoor ride.
    func rideSession(_ session: PlannedSession?) {
        guard AppTab.ridesInTheWorld, let template = session?.rideTemplate else { return startRide(session) }
        guard isSignedIn else { return showsSignIn = true }
        openZephyrRide(template: template, session: session)
    }

    /// Straight onto the best route for a workout, ready to start: the Edge's Start and `-ZephyrRoute workout`.
    func rideWorkoutNow(template: WorkoutTemplate, session: PlannedSession?) async {
        let ftp = training.ftp, physics = ridePhysics
        let best = await Task.detached(priority: .userInitiated) {
            RouteWorkout.best(for: template, ftp: ftp, physics: physics)
        }.value
        guard let best, await readyToRide(best.route, title: template.name) else { return }
        select(.zephyrRide)
        startZephyrRide(route: best.route, workout: best, template: template, session: session)
    }

    /// Returns once the route is ready for the engine, measured off the main thread and its world tiles fetched,
    /// silently, while Zephyr Ride shows the loading card; false if the rider closed the card meanwhile or the tiles
    /// couldn't come (offline).
    func readyToRide(_ route: Route, title: String? = nil) async -> Bool {
        let fetches = EngineTiles.mayNeedFetch(route)
        guard !EngineRoutes.isRideReady(route) || fetches else { return true }
        let id = UUID()
        zephyrRideStarting = ZephyrRideStart(id: id, title: title ?? route.name)
        select(.zephyrRide)
        async let measured: Void = EngineRoutes.prepareRide(route)
        let fetched = fetches ? await EngineTiles.fetch(route) : true
        await measured
        guard let starting = zephyrRideStarting, starting.id == id else { return false }
        zephyrRideStarting = nil
        guard fetched else { return false }
        startsZephyrRideWhenReady = starting.armed
        return true
    }

    /// The loading card's Start while the route is measured: the ride starts once its world is in, as its own card's does.
    func armZephyrRideStart() {
        zephyrRideStarting?.armed = true
    }

    func cancelZephyrRideStart() {
        zephyrRideStarting = nil
    }

    /// The route detail's Start: `startZephyrRide` once the route is ready, so the main thread never measures it.
    func startZephyrRideWhenReady(route: Route, workout: RouteWorkout? = nil, template: WorkoutTemplate? = nil,
                                  session: PlannedSession? = nil) async {
        guard await readyToRide(route, title: template?.name) else { return }
        startZephyrRide(route: route, workout: workout, template: template, session: session)
    }

    /// A route on its own, or a workout laid along it (the waiting workout unless another is given).
    func startZephyrRide(route: Route, workout: RouteWorkout? = nil, template: WorkoutTemplate? = nil, session: PlannedSession? = nil,
                         startM: Double? = nil, event: RideEvent? = nil, fromMarketSquare: Bool = false, pacer: Pacer? = nil) {
        if let template { zephyrRideWorkout = (template, session) } else if workout == nil { zephyrRideWorkout = nil }
        let pending = zephyrRideWorkout
        // A free ride carries on where the last ended; a start given in metres (`-ZephyrRouteKm`) counts from Market Square.
        let free = route.id == EngineFreeRide.routeID
            ? EngineFreeRide(from: freeRideMemory.start(fromMarketSquare: fromMarketSquare || startM != nil)) : nil
        let ride = ZephyrRideSession(route: route, freeRide: free,
                                     workout: workout, template: workout == nil ? nil : pending?.template,
                                     session: workout == nil ? nil : pending?.session, startM: startM ?? free?.startM,
                                     ftp: training.ftp,
                                     profile: training.profile, trainer: trainer,
                                     history: SegmentHistory(activities: training.activities), world: .starting,
                                     conditions: rideConditions,
                                     pacer: pacer, event: event, feel: ZephyrPreferences.trainerFeel(in: preferences),
                                     bike: training.rideBike)
        wire(ride)
        zephyrRide = ride
        // Riding on this device, it's no Mac ride's companion.
        showsRideRemote = false
        if startsZephyrRideWhenReady { ride.start() }
        startsZephyrRideWhenReady = false
    }

    /// The server's judgement of the ride once its upload is answered; until then the summary shows the ride's own.
    func judgedActivity(of ride: ZephyrRideSession) -> Activity? {
        guard lastRideUpload == .saved, let id = ride.savedActivity?.id else { return nil }
        return training.activities.first { $0.id == id }
    }

    /// Where this rider's ride galleries are kept: the mock's under a scratch folder.
    var galleryStore: RideGalleryStore {
        isMock ? .temporary : galleryRoot.map(RideGalleryStore.init(root:)) ?? .standard
    }

    /// The ride's callbacks into the app: saving, the checkpoint, FTP, trainer feel and the live level-up; and the fan.
    func wire(_ ride: ZephyrRideSession) {
        ride.fan = fan
        ride.onFeelChange = { [preferences] in ZephyrPreferences.save($0, in: preferences) }
        ride.onShift = { [shifters] up in shifters.zwift.buzz(up: up) }
        ride.gallery.store = galleryStore
        ride.onStart = { [weak self, weak ride] in
            if let ride { self?.rideStarted(kind: ride.telemetryKind, planned: ride.isPlanned) }
        }
        ride.onFinish = { [weak self, weak ride] activity, fit in
            guard let ride else { return }
            if let spot = ride.freeRide?.spot(at: ride.distance) { self?.freeRideMemory.remember(spot) }
            self?.zephyrRideFinished(ride, activity: activity, fit: fit)
        }
        ride.onCheckpoint = { [weak self] checkpoint in
            if let checkpoint { self?.checkpoints.save(checkpoint) } else { self?.checkpoints.clear() }
        }
        ride.onAcceptFTP = { [weak self] ftp in Task { await self?.setFTP(ftp) } }
        ride.onAcceptThresholdHR = { [weak self] bpm in Task { await self?.training.updateProfile { $0.thresholdHeartRateOverride = bpm } } }
        ride.timeScale = LaunchOptions.rideSpeed
        if let api = training.api {
            ride.followLobby(WorldLobbyLink(lobby: { try? await api.worldLobby() },
                                            kudos: { id in try? await api.sendKudos(to: id) }))
            if isSignedIn {
                let defaults = preferences
                ride.followSegmentResults(SegmentResultsLink(fetch: { try? await api.worldSegments() },
                                                             cached: { SegmentResultsCache.load(from: defaults) },
                                                             keep: { SegmentResultsCache.save($0, in: defaults) }))
            }
        }
        let snapshot = LaunchOptions.levelUpIn.map(training.progression.ride.minutesShortOfNextLevel) ?? training.progression.ride
        ride.progressAnnouncer = RideProgressAnnouncer(snapshot: snapshot, routeID: ride.freeRide == nil ? ride.route.id : nil,
                                                       today: RideProgressSnapshot.day(of: .now))
    }

    /// Today's planned ride, for starting it part-way through a ride; it counts in the plan as that session.
    var todaysRideToStart: (template: WorkoutTemplate, session: PlannedSession)? {
        guard isSignedIn, let session = training.todaysSessions.first(where: { $0.kind.isRide && $0.status == .planned }),
              let template = session.rideTemplate else { return nil }
        return (template, session)
    }

    /// Today's planned ride or, on a rest day, the next one still planned this week: for `-ZephyrRoute workout` and
    /// tests, so they don't depend on the day they run.
    var plannedRideThisWeek: PlannedSession? {
        (training.todaysSessions + (training.currentWeek?.sessions ?? []))
            .first { $0.kind.isRide && $0.status == .planned && $0.rideTemplate != nil }
    }

    /// A rest day's Ride anyway: Zephyr Ride's routes where the world renders, otherwise an easy indoor ride.
    func rideAnyway() {
        guard AppTab.ridesInTheWorld else { return startRide(nil) }
        guard isSignedIn else { return showsSignIn = true }
        clearZephyrRideWorkout()
        select(.zephyrRide)
    }

    /// A workout started from the ride's controls (or the phone): from here, in ERG, the trainer easing across.
    func startWorkoutInRide(_ template: WorkoutTemplate, session: PlannedSession? = nil) {
        zephyrRide?.startWorkout(template, session: session)
    }

    func closeZephyrRide() {
        // Leaving the summary any way but Discard keeps the ride as it stands.
        if rideSave != nil { saveRide() }
        rideSave = nil
        if let zephyrRide { rideClosedUnsaved(zephyrRide) }
        if zephyrRide?.phase == .riding { zephyrRide?.discard() }
        if let ride = zephyrRide, ride.savedActivity == nil { ride.gallery.discard() }
        // A resumed ride closed before it rode on is still on disk: offer it again.
        if let ride = zephyrRide, ride.resumes, ride.phase == .ready { unfinishedRide = checkpoints.load() }
        zephyrRide = nil
        zephyrRideWorkout = nil
    }

    /// `-ZephyrRoute`: straight onto the road (or today's workout on its route), with the mock trainer pedalling when
    /// running on fixtures.
    func launchRide(on route: Route?, pacer: Pacer? = nil) async {
        if let route {
            select(.zephyrRide)
            guard await readyToRide(route) else { return }
            startZephyrRide(route: route, startM: pacer == nil ? LaunchOptions.routeKm.map { $0 * 1000 } : nil, pacer: pacer)
        } else {
            let session = plannedRideThisWeek
            let template = session?.rideTemplate ?? training.todayAnswer?.unplanned.flatMap { WorkoutLibrary.template(id: $0.rideTemplateId) }
            guard let template else { return }
            await rideWorkoutNow(template: template, session: session)
        }
        guard isMock, let mock = trainer as? MockTrainer else { return }
        mock.connect(MockTrainer.kickr)
        if LaunchOptions.mockSensors {
            mock.connect(MockTrainer.powerMeter)
            mock.connect(MockTrainer.cadence)
        }
        zephyrRide?.start()
        #if DEBUG
        if let script = LaunchOptions.rideScript { await play(script) }
        #endif
        // `-ZephyrRideWorkout today|<template id>`: that workout starts part-way through, after half a minute of riding.
        guard let id = LaunchOptions.rideWorkout else { return }
        try? await Task.sleep(for: .seconds(30))
        if id == "today", let today = todaysRideToStart {
            startWorkoutInRide(today.template, session: today.session)
        } else if let template = WorkoutLibrary.template(id: id) {
            startWorkoutInRide(template)
        }
    }

    /// Market Square's free ride; its route's id is what starts a free ride, wherever the last one ended.
    static var freeRideStart: EngineFreeRide {
        guard let ride = EngineFreeRide() else { fatalError("The ride engine has no world for a free ride") }
        return ride
    }

    /// A route's badge, only when signed in: signed out, whatever history is on the Mac isn't the rider's to show.
    func routeBadge(for routeID: String) -> RouteBadge? {
        isSignedIn ? training.progression.badge(for: routeID) : nil
    }

    /// The rider and bike for route estimates: the profile's weight.
    var ridePhysics: RidePhysics { RidePhysics(riderKg: training.profile.weightKg) }
}

/// A ride waiting on its route: what the loading card names, and whether its Start was pressed.
struct ZephyrRideStart {
    let id: UUID
    let title: String
    var armed = false
}
