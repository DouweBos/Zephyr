// Ride/ZephyrRideSession.swift
// Zephyr
//
// One Zephyr Ride as the app shows it. The ride engine runs it (`EngineRide`): physics, the bunch, drafting, the
// workout, segments, the event, race watch, the trainer's commands and the recording. This view model hands it time,
// the trainer link and the rider's controls, and shows what it says.

import Foundation
import RideEngineC
import Observation
import os
import ZephyrKit

/// How far the world a ride draws has got: Zephyr World starting, then building the tiles round the rider (flat: at once).
enum WorldLoad: Equatable {
    case starting
    case building(Double)
    case ready
}

@MainActor
@Observable
final class ZephyrRideSession {
    enum Phase: Equatable { case ready, riding, finished }

    /// Tells the phone one ride from the next.
    let id = UUID()
    private(set) var route: Route
    /// Riding free: the road ahead grows at each junction, the way the rider chose to turn.
    private(set) var freeRide: EngineFreeRide?
    /// Riding free, the next fork's ways on; shown by `shownTurnCards` near it.
    private(set) var turnCards: TurnChoice?
    /// The workout riding now, laid along the route when there is one; nil riding free.
    var workout: RouteWorkout?
    var template: WorkoutTemplate?
    /// The workout ridden for the plan and the ride seconds it covered, kept once it's dropped back to free riding.
    var workoutPart: WorkoutPart?
    var plannedSession: PlannedSession? { workoutPart?.session }
    let ftp: Double
    private(set) var phase: Phase = .ready
    private(set) var isPaused = false
    private(set) var world: WorldLoad
    private(set) var startsWhenReady = false
    // The world reads these every frame; views refresh with the once-a-second status, so the HUD doesn't re-render at 20 Hz.
    @ObservationIgnored private(set) var distance: Double
    @ObservationIgnored private(set) var speed = 0.0
    @ObservationIgnored private(set) var climbed = 0.0
    /// You as the world's last frame drew you; `shownSide`, the island it shows, is observed so the map switches with it.
    @ObservationIgnored private(set) var shown: RideShown?
    private(set) var shownSide = 0
    var standings: [GroupStanding] = []
    private(set) var draft = 0.0
    private(set) var draftWatts = 0.0
    /// The pacer's group you're in or the nearest pacer on your road; an event's group ride leader.
    var pacerGroup: PacerGroupStatus?
    /// How many ride on Aeolia right now, you included; nil in an event.
    private(set) var ridingOnAeolia: Int?
    /// The time ridden in each pacer's group so far, a minute or more.
    private(set) var groupTimes: [PacerGroupTime] = []
    var player: WorkoutPlayer?
    /// The watts ridden so far in the workout's current interval.
    var intervalAverage: Double?
    /// The seconds ridden and their streams, copied from the engine's recording as it goes.
    private(set) var seconds = 0
    private(set) var recorder = RideStreams()
    private(set) var displayPower: Int?
    internal(set) var savedActivity: Activity?
    /// The saved ride's FIT file, as the engine wrote it: what uploads and Export FIT send.
    internal(set) var savedFIT: Data?
    /// The ride's seconds per power band, as the engine counted them at the finish.
    internal(set) var powerHistogram: PowerHistogram?
    var compliance: WorkoutCompliance?
    internal(set) var testResults: [TestResult] = []
    internal(set) var suggestedFTP: Double?
    private(set) var acceptedFTP = false
    @ObservationIgnored var onAcceptFTP: (Double) -> Void = { _ in }
    @ObservationIgnored var onAcceptThresholdHR: (Int) -> Void = { _ in }
    @ObservationIgnored var suggestedThresholdHR: Int?
    let history: SegmentHistory
    var liveSegment: SegmentTimer.Live?
    /// The engine's gap to your best's ghost in the pass under way: negative ahead.
    var ghostGap: Double?
    /// The next rider ahead on the leaderboard of the pass under way.
    var headToHead: SegmentHeadToHead?
    var segmentResult: SegmentEffort?
    /// The shown result's leaderboard place and PR.
    var segmentPlace: SegmentPlace?
    private(set) var efforts: [SegmentEffort] = []
    var feel: TrainerFeel
    private(set) var gear = VirtualGears.neutral
    private(set) var shownGear: Int?
    private(set) var canShift = false
    private(set) var ridesTheRoad = true
    private(set) var isErg = false
    private(set) var isRidingWorkout = false
    private(set) var lapCount = 1
    @ObservationIgnored var onFeelChange: (TrainerFeel) -> Void = { _ in }
    @ObservationIgnored var onShift: (Bool) -> Void = { _ in }
    @ObservationIgnored let trainer: any TrainerControlling
    @ObservationIgnored var fan: FanStore?
    @ObservationIgnored let profile: AthleteProfile
    /// The Garage frame and wheels ridden, with their drag and mass from the server's shop; nil rides the standard bike.
    @ObservationIgnored let bike: RideBike?
    @ObservationIgnored let engine: EngineRide
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored var lobbyTask: Task<Void, Never>?
    @ObservationIgnored var lobbyLink: WorldLobbyLink?
    /// The summary's finish still was asked for.
    @ObservationIgnored var finishSnapped = false
    /// When the world's refresh last ran the ride, and the real time it has run since the HUD last read it.
    @ObservationIgnored private var framedAt: ContinuousClock.Instant?
    @ObservationIgnored private var unshown = 0.0
    @ObservationIgnored private var revision = -1
    var announcement: RideAnnouncement?
    @ObservationIgnored var progressAnnouncer: RideProgressAnnouncer?
    @ObservationIgnored var onFinish: (Activity, Data?) -> Void = { _, _ in }
    @ObservationIgnored var onStart: () -> Void = {}
    /// Every 10 s of riding (from a minute in) the ride's checkpoint; nil once it's saved or discarded.
    @ObservationIgnored var onCheckpoint: (RideCheckpoint?) -> Void = { _ in }
    @ObservationIgnored var resumes = false
    /// The pacer whose group the ride started in.
    @ObservationIgnored let pacer: Pacer?
    let conditions: RideConditions
    let event: RideEvent?
    @ObservationIgnored var eventSession: PlannedSession?
    var penSeconds: Double?
    var racePosition: RacePosition?
    var lineBanner: LineResult?
    var eventFinishedSec: Int?
    var eventResult: EventResult?
    var fence: FenceStatus?
    var eventLeftSec: Int?
    var catchUp: CatchUpStatus?
    var rivalIDs: Set<Int> = []
    private(set) var rivalPicks: RivalPicks?
    private(set) var rivalDistances: [Double] = []
    /// The riders drawn round you, slot by slot (nil where a slot is empty), their places on the road, how many ride
    /// and your category.
    private(set) var riders: [RideStatus.Bot?] = []
    private(set) var packDistances: [Double] = []
    /// An event's arches and pen along the route, for the minimap.
    private(set) var course: EventCourseLayout?
    private(set) var riderCount = 1
    private(set) var category: RaceCategory?
    var watchStatus: RaceWatchStatus?
    private(set) var isWatching = false
    private(set) var canWatch = false
    private(set) var watchedRiderID: Int?
    @ObservationIgnored private(set) var scriptSecond = 0
    var camera = ZephyrPreferences.rideCamera()
    var isCleanView = false
    var cleanViewSince: Date?
    let gallery = RideGallery()
    @ObservationIgnored private(set) var cues: [SoundCue] = []

    static let tickRate = 20.0
    /// Ride seconds per real second: 1, unless sped up for testing (`-ZephyrRideSpeed`).
    @ObservationIgnored var timeScale = 1
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "ZephyrRide")

    init(route: Route, freeRide: EngineFreeRide? = nil, workout: RouteWorkout? = nil, template: WorkoutTemplate? = nil,
         session: PlannedSession? = nil, startM: Double? = nil, ftp: Double, profile: AthleteProfile,
         trainer: any TrainerControlling, history: SegmentHistory = SegmentHistory(activities: []),
         world: WorldLoad = .ready, conditions: RideConditions? = nil, pacer: Pacer? = nil, day: Date = .now,
         event: RideEvent? = nil, feel: TrainerFeel = .standard, restore: String? = nil, bike: RideBike? = nil) {
        let template = template.map { profile.asRidden($0) }
        let road = freeRide?.route ?? route
        self.route = road
        self.feel = feel
        self.freeRide = freeRide
        self.workout = workout
        self.template = template
        workoutPart = template.map { WorkoutPart(template: $0, session: session, startSec: 0) }
        self.ftp = ftp
        self.profile = profile
        self.bike = bike
        self.trainer = trainer
        self.history = history
        self.world = world
        self.conditions = conditions ?? RideConditions()
        self.event = event
        self.pacer = pacer
        distance = startM ?? workout?.startM ?? 0
        turnCards = freeRide?.turnCards(at: startM ?? workout?.startM ?? 0)
        let setup = Self.setup(route: road, startM: distance, ftp: ftp, profile: profile, template: template, session: session,
                               pacer: pacer, day: day, event: event, feel: feel, worldReady: world == .ready, restore: restore,
                               bike: bike)
        guard let engine = EngineRide(setup: setup) ?? EngineRide(setup: Self.setup(route: road, startM: distance, ftp: ftp,
                                                                                     profile: profile, day: day)) else {
            fatalError("The ride engine refused a plain ride: \(EngineRide.lastError)")
        }
        self.engine = engine
        if restore != nil { resumes = true }
        sync()
        startTicking()
    }

    var metrics: TrainerMetrics { trainer.metrics }
    var isTrainerConnected: Bool {
        if case .connected = trainer.state { return true }
        return false
    }
    @ObservationIgnored private(set) var startDistance = 0.0
    var ridden: Double { distance - startDistance }
    var lap: Int { route.isLoop ? Int(distance / route.lengthM) - Int(startDistance / route.lengthM) + 1 : 1 }
    var junctionAhead: (name: String, metres: Double)? {
        guard let freeRide, let junction = freeRide.nextJunction else { return nil }
        return (junction.name, freeRide.metresToJunction(from: distance))
    }
    var grade: Double { route.smoothedGrade(at: distance) }
    var stretch: SurfaceStretch? { route.stretch(at: distance) }
    var surface: RoadSurface { stretch?.surface ?? .asphalt }
    var upcomingClimb: Climb? { route.climb(near: distance) }
    var climbKilometre: ClimbKilometre? { route.climbKilometre(at: distance) }
    var title: String { template?.name ?? route.name }
    var isWorldReady: Bool { world == .ready }
    var endNeedsConfirmation: Bool { phase == .riding && seconds >= 60 }
    var atmosphere: Atmosphere {
        var atmosphere = conditions.atmosphere
        let here = route.position(at: distance)
        atmosphere.weather.windSpeed += SummitWind.extra(x: here.x, y: here.y, elevationM: here.elevationM)
        return atmosphere
    }

    /// A rider round you by name, drawn or in the standings, for ride scripts.
    func riderID(named name: String) -> Int? {
        riders.compactMap(\.self).first { $0.name.localizedCaseInsensitiveContains(name) }?.id
            ?? standings.first { !$0.isYou && $0.name.localizedCaseInsensitiveContains(name) }?.id
    }

    func cue(_ cue: SoundCue) {
        cues.append(cue)
    }

    func takeCues() -> [SoundCue] {
        defer { cues = [] }
        return cues
    }

    /// The world's progress; once it's in, the engine lets a start asked for while it loaded go ahead.
    func worldLoading(_ load: WorldLoad) {
        guard load != world else { return }
        world = load
        if load == .ready { command(["do": "worldLoaded"]) }
    }

    /// The engine starts the ride at the first pedal stroke once the world is in; kept for the controls' Start.
    func noticePedalling() {}

    func start() {
        command(["do": "start"])
        startsWhenReady = phase == .ready && !isWorldReady
    }

    /// 20 Hz on the main actor, from the moment the ride exists: the engine waits for the world and the gun itself.
    /// It stands by while the world's display refresh runs the ride (`advanceFrame`).
    private func startTicking() {
        let dt = 1 / Self.tickRate
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Int(1000 / Self.tickRate)))
                guard let self else { return }
                if let framed = self.framedAt, framed.duration(to: .now) < .milliseconds(250) { continue }
                self.tick(dt: dt * Double(self.timeScale))
            }
        }
    }

    /// The engine `dt` ride seconds on with the trainer's readings; then the trainer told, and the ride shown.
    func tick(dt: Double) {
        guard phase != .finished else { return }
        run(dt: dt)
        show()
    }

    /// The world drew a frame: the map follows the island it shows from the same frame.
    func drawn(_ shown: RideShown) {
        self.shown = shown
        if shown.side != shownSide { shownSide = shown.side }
    }

    /// The world's display refresh: the ride `dt` real seconds on, so each frame draws the sim where it is between its
    /// ticks; the HUD's numbers still read at the ticker's rate.
    func advanceFrame(dt: Double) {
        guard phase != .finished else { return }
        framedAt = .now
        let dt = dt * Double(timeScale)
        run(dt: dt)
        unshown += dt / Double(timeScale)
        if unshown >= 1 / Self.tickRate {
            unshown = 0
            show()
        }
    }

    private func run(dt: Double) {
        // The hour and weather move only while riding, as the ride's clock does.
        if phase == .riding, !isPaused { conditions.step(dt: dt) }
        engine.advance(dt: dt, link: trainer.link, trainerNow: trainer.linkNow, unix: Date.now.timeIntervalSince1970)
        trainer.linkAdvanced()
    }

    private func show() {
        growRoad()
        sync()
    }

    /// Reads the engine: the frame's numbers always, the status when it changed, then what happened.
    func sync() {
        let n = engine.numbers
        distance = n.distance
        speed = n.speed
        climbed = n.climbed
        scriptSecond = Int(n.script_second)
        if Int(n.revision) != revision {
            revision = Int(n.revision)
            if let status = engine.status() { apply(status, numbers: n) }
        }
        handle(engine.takeEvents())
    }

    private func growRoad() {
        defer { turnCards = freeRide?.turnCards(at: distance) }
        guard let ride = freeRide, ride.extendIfNeeded(at: distance) else { return }
        freeRide = ride
        route = ride.route
        command(["do": "route", "route": ride.routeJSON])
        if let warning = ride.warning {
            Self.log.info("Free ride turns round at \(Int(self.distance), privacy: .public) m: the ground ahead isn't on the device")
            post(RideAnnouncement(kind: .turnRound, message: warning))
        }
    }

    /// Which way to go at the next junction; the road ahead is fixed once it's within sight.
    func setTurn(_ turn: Turn) {
        guard let ride = freeRide else { return }
        ride.turn = turn
        freeRide = ride
        turnCards = ride.turnCards(at: distance)
    }

    /// An arrow key riding free: the card beside the chosen one while they show, otherwise that turn (again for
    /// straight on) at the next junction.
    func stepTurn(left: Bool) {
        if let cards = turnCards, cards.shows, !cards.locked {
            if let turn = cards.step(left: left) { setTurn(turn) }
        } else {
            let turn: Turn = left ? .left : .right
            setTurn(nextTurn == turn ? .straight : turn)
        }
    }

    /// The turn cards while they show: near a fork, until the rider passes it.
    var shownTurnCards: TurnChoice? { turnCards.flatMap { $0.shows ? $0 : nil } }

    var nextTurn: Turn? { freeRide?.turn }

    func togglePause() {
        guard phase == .riding, !isWatching else { return }
        command(["do": "pause"])
        driveFan()
    }

    func toggleErg() { command(["do": "erg"]) }
    func handOver() { command(["do": "handOver"]) }
    func adjustIntensity(up: Bool) { command(["do": "intensity", "up": up]) }
    func skipInterval() { command(["do": "skip"]) }
    func extendInterval() { command(["do": "extend"]) }
    func finish() { command(["do": "finish"]) }
    func discard() { command(["do": "discard"]) }
    func saveAsRidden() { command(["do": "saveAsRidden"]) }

    func acceptSuggestedFTP() {
        guard let suggestedFTP, !acceptedFTP else { return }
        acceptedFTP = true
        onAcceptFTP(suggestedFTP)
        suggestedThresholdHR.map(onAcceptThresholdHR)
    }

    /// One control into the engine, the ride shown again at once.
    func command(_ command: [String: Any]) {
        if !engine.command(command) {
            Self.log.error("The ride engine refused \(command, privacy: .public): \(EngineRide.lastError, privacy: .public)")
        }
        engine.advance(dt: 0, link: trainer.link, trainerNow: trainer.linkNow, unix: Date.now.timeIntervalSince1970)
        trainer.linkAdvanced()
        sync()
    }

    /// Stops the ticker once the ride is over and its summary is in.
    func stopTicking() {
        ticker?.cancel()
        lobbyTask?.cancel()
    }

    /// The recording since the last second the app has, for the HUD's graph and averages.
    func refreshStreams() {
        guard seconds > recorder.seconds, let more = engine.recording(from: recorder.seconds) else { return }
        recorder.append(more)
    }

    /// The phase, workout and bunch as the engine's status says.
    private func apply(_ s: RideStatus, numbers n: RideSessionNumbers) {
        phase = s.phase == "riding" ? .riding : s.phase == "finished" ? .finished : .ready
        if phase != .ready { startsWhenReady = false }
        isPaused = s.isPaused
        penSeconds = s.penSeconds
        seconds = Int(n.seconds)
        startDistance = s.startDistance
        draft = n.draft
        draftWatts = s.draftWatts
        displayPower = n.display_power.isNaN ? nil : Int(n.display_power)
        standings = s.standings
        if s.pacerGroup != pacerGroup { pacerGroup = s.pacerGroup }
        ridingOnAeolia = s.ridingOnAeolia
        if s.groupTimes != groupTimes { groupTimes = s.groupTimes }
        player = s.player
        intervalAverage = s.intervalAverage
        isRidingWorkout = s.isRidingWorkout
        isErg = s.isErg
        if s.feel != feel { feel = s.feel }
        gear = s.gear
        shownGear = s.shownGear
        canShift = s.canShift
        ridesTheRoad = s.ridesTheRoad
        lapCount = s.lapCount
        if let end = s.workoutPart?.endSec, workoutPart?.endSec != end { workoutPart?.endSec = end }
        applySegments(s)
        efforts = s.efforts
        let said = s.announcement.flatMap { a in
            RideAnnouncement.Kind(rawValue: a.kind).map {
                RideAnnouncement(kind: $0, message: a.message, level: a.level, unlock: a.unlock, rider: a.rider)
            }
        }
        if said != announcement { announcement = said }
        racePosition = s.racePosition
        lineBanner = s.lineBanner
        fence = s.fence
        catchUp = s.catchUp
        eventFinishedSec = s.eventFinishedSec
        eventResult = s.eventResult
        eventLeftSec = s.eventLeftSec
        rivalIDs = Set(s.rivalIDs)
        rivalPicks = s.rivalPicks
        rivalDistances = s.rivalDistances
        if s.riders != riders { riders = s.riders }
        packDistances = s.packDistances
        if s.course != course { course = s.course }
        riderCount = s.riderCount
        category = s.category
        canWatch = s.canWatch
        isWatching = s.isWatching
        watchedRiderID = s.watchedRiderID
        watchStatus = s.watchStatus
        if phase == .riding, Int(n.seconds) != recorder.seconds { refreshStreams() }
        if phase == .riding { everySecond() }
    }

    /// Once a status, while riding: what only the app does (the fan, the rider's progress lines).
    private func everySecond() {
        driveFan()
        guard var announcer = progressAnnouncer else { return }
        let lines = announcer.update(seconds: seconds, riddenM: ridden, climbedM: climbed, segmentIDs: efforts.map(\.segmentID))
        progressAnnouncer = announcer
        for line in lines { post(line) }
    }

    /// A line from outside the race (a new level, a badge), queued by the engine's announcer so lines never stack.
    func post(_ line: RideAnnouncement) {
        var said: [String: Any] = ["kind": line.kind.rawValue, "message": line.message]
        if let level = line.level { said["level"] = level }
        if let unlock = line.unlock { said["unlock"] = unlock }
        command(["do": "post", "announcement": said])
    }
}
