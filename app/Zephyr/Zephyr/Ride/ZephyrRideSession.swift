// Ride/ZephyrRideSession.swift
// Zephyr
//
// One Zephyr Ride: moves the rider along a route or freely round the island from their power, tells the trainer the
// road's gradient and surface or the workout's target (ERG), shakes the bike for the surface where the trainer can,
// records, and saves an activity with the distance and climbing.

import Foundation
import Observation
import ZephyrKit

/// How far the world a ride draws has got: Zephyr World starting, then building the tiles round the rider; the
/// flat ride view is ready at once.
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
    private(set) var freeRide: FreeRide?
    /// The workout riding now, laid along the route when there is one; nil riding free.
    var workout: RouteWorkout?
    var template: WorkoutTemplate?
    /// The workout ridden for the plan and the ride seconds it covered, kept once it's dropped back to free riding.
    var workoutPart: WorkoutPart?
    var plannedSession: PlannedSession? { workoutPart?.session }
    let ftp: Double
    private(set) var phase: Phase = .ready
    private(set) var isPaused = false
    /// The ride waits for its world: the clock, the recording and the trainer start once it's in.
    private(set) var world: WorldLoad
    /// Start was asked for while the world loaded: it starts the moment the world is in.
    private(set) var startsWhenReady = false
    // The world reads these every frame; views refresh with the once-a-second readout, so the HUD doesn't re-render at 20 Hz.
    /// Metres ridden since the start, laps included.
    @ObservationIgnored private(set) var distance: Double
    /// m/s.
    @ObservationIgnored private(set) var speed = 0.0
    @ObservationIgnored private(set) var climbed = 0.0
    /// The riders round you, moved every tick; the world reads them every frame.
    @ObservationIgnored var group: GroupRide
    /// The rider list and your draft (its average over the last second), for the HUD once a second.
    var standings: [GroupStanding] = []
    private(set) var draft = 0.0
    /// Riding with a pace partner: who, at what W/kg, and how far off they are, once a second.
    var partner: PacePartnerStatus?
    /// Riding a steady session on a partner at its target (not a zone partner), who stays for the ride.
    @ObservationIgnored let partnerIsSessionTarget: Bool
    var player: WorkoutPlayer?
    var recorder = RideRecorder()
    private(set) var displayPower: Int?
    private(set) var savedActivity: Activity?
    /// Each second's power against the interval it was ridden in; how the workout went once it's saved.
    var tracker = ComplianceTracker()
    var compliance: WorkoutCompliance?
    /// A fitness test's numbers from its part of the ride, and the FTP it points to, for the summary.
    private(set) var testResults: [TestResult] = []
    private(set) var suggestedFTP: Double?
    private(set) var acceptedFTP = false
    @ObservationIgnored var onAcceptFTP: (Double) -> Void = { _ in }
    /// A 20-minute test with heart rate measures threshold HR too, set with its FTP.
    @ObservationIgnored var onAcceptThresholdHR: (Int) -> Void = { _ in }
    private var suggestedThresholdHR: Int?
    /// You and the group timed over the route's segments; your records from earlier rides.
    @ObservationIgnored var segments = SegmentTimer()
    let history: SegmentHistory
    /// Your pass under way and your last finished effort, refreshed once a second.
    var liveSegment: SegmentTimer.Live?
    var segmentResult: SegmentEffort?
    @ObservationIgnored var resultShownAt = 0.0
    /// How the trainer feels the road in SIM (difficulty, descents, steady climb, virtual shifting); never the world.
    var feel: TrainerFeel
    var gears = VirtualGears()
    /// The cadence the gear is reckoned at, averaged so the trainer doesn't hunt.
    @ObservationIgnored var gearCadence = CadenceAverage()
    /// Each second the gear setting the trainer changed, for the saved ride and its FIT.
    @ObservationIgnored var gearChanges: [GearChange] = []
    @ObservationIgnored var onFeelChange: (TrainerFeel) -> Void = { _ in }
    /// A virtual gear changed, harder (true) or easier: a Zwift Play buzzes.
    @ObservationIgnored var onShift: (Bool) -> Void = { _ in }
    @ObservationIgnored let trainer: any TrainerControlling
    /// The smart fan, following the ride's speed or heart rate as the rider chose.
    @ObservationIgnored var fan: FanStore?
    @ObservationIgnored let physics: RidePhysics
    @ObservationIgnored let profile: AthleteProfile
    @ObservationIgnored private let startDistance: Double
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var lastSecond = Date.now
    @ObservationIgnored private var director = TrainerDirector()
    /// Easing the trainer between the road and a workout's target after the rider switched.
    @ObservationIgnored var handover: TrainerHandover?
    /// Seconds into the ride where a lap starts: a lap pressed, or a workout started or dropped.
    @ObservationIgnored var lapMarks: [Int] = []
    /// What the race round you is doing in a free ride, one calm line at a time.
    @ObservationIgnored var announcer = RideAnnouncer()
    var announcement: RideAnnouncement?
    /// What the ride earns as it goes (a level, a badge), said through the announcer.
    @ObservationIgnored var progressWatch: RideProgressWatch?
    @ObservationIgnored private var recent: [Double] = []
    @ObservationIgnored private var draftSum = 0.0
    @ObservationIgnored private var draftTicks = 0
    @ObservationIgnored var onFinish: (Activity) -> Void = { _ in }
    /// Every 10 s of riding (from a minute in) the ride's checkpoint; nil once it's saved or discarded.
    @ObservationIgnored var onCheckpoint: (RideCheckpoint?) -> Void = { _ in }
    /// Restored from a checkpoint: the next start carries on its recording after the gap.
    @ObservationIgnored var resumes = false
    /// The pace partner ridden with now, for the checkpoint.
    @ObservationIgnored var partnerChoice: PacePartner?
    /// The world's hour, weather and sound; scenery only, never resistance or speed.
    let conditions: RideConditions
    /// The event this ride is (its pen, field and results), and the planned session a race or group ride stands in for.
    let event: RideEvent?
    @ObservationIgnored var eventSession: PlannedSession?
    /// Seconds left in the pen before the gun; nil outside one.
    var penSeconds: Double?
    /// Your race position and the last sprint or KOM line's points, once a second.
    var racePosition: RacePosition?
    var lineBanner: LineResult?
    @ObservationIgnored var lineShownAt = 0.0
    @ObservationIgnored var lineShownKey: String?
    @ObservationIgnored var eventLapsMarked = 0
    /// When you crossed the event's line, on the ride's clock.
    var eventFinishedSec: Int?
    /// Off the front of a group ride: the fence's countdown, once a second; and when you left the event for it.
    var fence: FenceStatus?
    var eventLeftSec: Int?
    /// Dropped from a group ride: the gap to the group and the sticky bottle, once a second.
    var catchUp: CatchUpStatus?
    /// The race's riders you picked as rivals.
    var rivalIDs: Set<Int> = []
    /// Watching the rest of the race after your line, and what it shows, once a second; the ride as it stood at the line.
    @ObservationIgnored var watch: RaceWatch?
    var watchStatus: RaceWatchStatus?
    @ObservationIgnored var atFinish: RideCheckpoint?
    @ObservationIgnored var watchSeconds = 0
    /// The camera Zephyr World shows the ride through, kept for the next ride.
    var camera = ZephyrPreferences.rideCamera()
    /// The clean view: every panel and the controls hidden over the world; and when it last came on, for its hint.
    var isCleanView = false
    var cleanViewSince: Date?
    /// The stills Zephyr World takes of the ride.
    let gallery = RideGallery()
    /// Chimes due (an interval changing, a segment starting or finishing), taken by the ride's sound.
    @ObservationIgnored private(set) var cues: [SoundCue] = []

    static let tickRate = 20.0
    static let checkpointSeconds = 10
    /// Ride seconds per real second: 1, unless sped up for testing (`-ZephyrRideSpeed`).
    @ObservationIgnored var timeScale = 1

    init(route: Route, freeRide: FreeRide? = nil, workout: RouteWorkout? = nil, template: WorkoutTemplate? = nil,
         session: PlannedSession? = nil, startM: Double? = nil, ftp: Double, profile: AthleteProfile,
         trainer: any TrainerControlling, history: SegmentHistory = SegmentHistory(activities: []),
         world: WorldLoad = .ready, conditions: RideConditions? = nil, partner: PacePartner? = nil, day: Date = .now,
         event: RideEvent? = nil, feel: TrainerFeel = .standard) {
        let template = template.map { profile.asRidden($0) }
        self.route = freeRide?.route ?? route
        self.feel = feel
        self.freeRide = freeRide
        self.workout = workout
        self.template = template
        workoutPart = template.map { WorkoutPart(template: $0, session: session, startSec: 0) }
        self.ftp = ftp
        self.profile = profile
        self.trainer = trainer
        self.history = history
        self.world = world
        self.conditions = conditions ?? RideConditions()
        partnerIsSessionTarget = partner?.isWorkoutTarget == true
        partnerChoice = partner
        physics = RidePhysics(riderKg: profile.weightKg)
        startDistance = startM ?? workout?.startM ?? 0
        distance = startDistance
        let road = freeRide?.route ?? route
        self.event = event
        let kg = profile.weightKg, from = startDistance
        group = event.map { GroupRide(event: $0, route: road, yourKg: kg, yourFTP: ftp, at: from, seed: Self.seed(for: $0.id, on: day)) }
            ?? GroupRide(seed: Self.seed(for: road.id, on: day), yourKg: profile.weightKg, yourFTP: ftp, at: startDistance,
                         isLoop: road.isLoop, partner: partner)
        // On a pace partner the workout is ridden on their wheel over the road (SIM), not held in ERG.
        group.ridesYourWorkout = template != nil && partner == nil
        standings = group.standings()
        self.partner = group.partnerStatus
        player = template.map { WorkoutPlayer(template: $0, ftp: ftp, variant: .indoor) }
        if partner != nil { player?.toggleErg() }
    }

    var metrics: TrainerMetrics { trainer.metrics }
    var isTrainerConnected: Bool {
        if case .connected = trainer.state { return true }
        return false
    }
    var ridden: Double { distance - startDistance }
    var lap: Int { route.isLoop ? Int(distance / route.lengthM) - Int(startDistance / route.lengthM) + 1 : 1 }
    /// The next junction and how far off it is, when riding free.
    var junctionAhead: (name: String, metres: Double)? {
        guard let freeRide, let junction = freeRide.nextJunction() else { return nil }
        return (junction.name, freeRide.metresToJunction(from: distance))
    }
    var grade: Double { route.smoothedGrade(at: distance) }
    /// The stretch of road under the rider: its surface and, for a named sector, its name.
    var stretch: SurfaceStretch? { route.stretch(at: distance) }
    var surface: RoadSurface { stretch?.surface ?? .asphalt }
    var upcomingClimb: Climb? { route.climb(near: distance) }
    /// The kilometre of a climb under way, as the boards beside the road read it.
    var climbKilometre: ClimbKilometre? { route.climbKilometre(at: distance) }
    var title: String { template?.name ?? route.name }
    /// The rider has ERG on (it may still let go for an all-out step or a collapsing cadence); off, the trainer rides the road.
    var isErg: Bool { player.map { !$0.isErgPaused && !$0.isPaused } ?? false }

    var isWorldReady: Bool { world == .ready }
    /// Ending asks first once the ride is long enough to save (a minute): a stray click shouldn't end an hour's ride.
    var endNeedsConfirmation: Bool { phase == .riding && recorder.seconds >= 60 }
    /// The hour and weather, with the Ventoux's summit wind: seen and heard only, as the trainer never gets wind.
    var atmosphere: Atmosphere {
        var atmosphere = conditions.atmosphere
        let here = route.position(at: distance)
        atmosphere.weather.windSpeed += SummitWind.extra(x: here.x, y: here.y, elevationM: here.elevationM)
        return atmosphere
    }

    func cue(_ cue: SoundCue) {
        cues.append(cue)
    }

    func takeCues() -> [SoundCue] {
        defer { cues = [] }
        return cues
    }

    /// The world's progress; once it's in, a start asked for while it loaded goes ahead.
    func worldLoading(_ load: WorldLoad) {
        guard load != world else { return }
        world = load
        guard load == .ready, startsWhenReady else { return }
        startsWhenReady = false
        start()
    }

    /// Once the world is in, turning the pedals starts the ride, as setting off on the road does.
    func noticePedalling() {
        guard phase == .ready, isWorldReady, (metrics.power ?? 0) > 0 || (metrics.cadence ?? 0) > 0 else { return }
        start()
    }

    func start() {
        // An event goes at the gun, not at the first pedal stroke.
        guard phase == .ready, (penSeconds ?? 0) <= 0 else { return }
        guard isWorldReady else {
            startsWhenReady = true
            return
        }
        if resumes { recorder.resume(at: .now) } else { recorder = RideRecorder(startDate: .now) }
        resumes = false
        phase = .riding
        lastSecond = .now
        pushTrainer()
        let speed = timeScale, dt = 1 / Self.tickRate
        ticker = Task { [weak self] in
            var clock = Date.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Int(1000 / Self.tickRate)))
                guard speed > 1 else {
                    self?.tick(dt: dt)
                    continue
                }
                // Sped up for testing: several ticks per wake on a clock of their own, so the ride's seconds keep pace.
                for _ in 0..<speed {
                    clock += dt
                    self?.tick(dt: dt, now: clock)
                }
            }
        }
    }

    /// Physics every tick; the workout, recording and trainer once a second.
    func tick(dt: Double, now: Date = .now) {
        guard phase == .riding, !isPaused else { return }
        let before = route.elevation(at: distance), power = metrics.power ?? 0
        conditions.step(dt: dt)
        // The surface under the wheels sets the rolling resistance.
        var physics = physics
        physics.crr = surface.crr
        group.step(route: route, distance: distance, speed: speed, power: power, dt: dt)
        // The sticky bottle moves you, never your power or the trainer.
        speed = group.towed(physics.advance(speed: speed, power: power, grade: grade, draft: group.you.draft, dt: dt))
        draftSum += group.you.draft
        draftTicks += 1
        distance += speed * dt
        growRoad()
        // Past the line while watching, nothing more is yours to time.
        if watch == nil { timeSegments(power: power, dt: dt) }
        climbed += max(0, route.elevation(at: distance) - before)
        // A hair under a second, so a sped-up clock's rounding never stretches a ride second to 21 ticks.
        guard now.timeIntervalSince(lastSecond) >= 0.999 else { return }
        lastSecond = now
        second()
    }

    func second() {
        if watch != nil { return watchSecond() }
        recorder.record(power: metrics.power, heartRate: metrics.heartRate, cadence: metrics.cadence, source: metrics.powerSource,
                        devices: metrics.devices)
        recorder.record(distanceM: ridden, altitudeM: route.elevation(at: distance))
        recordGear()
        recent = (recent + [metrics.power ?? 0]).suffix(3)
        displayPower = Int((recent.reduce(0, +) / Double(recent.count)).rounded())
        draft = draftTicks > 0 ? draftSum / Double(draftTicks) : group.you.draft
        draftSum = 0
        draftTicks = 0
        standings = group.standings()
        partner = group.partnerStatus
        refreshSegments()
        refreshEvent()
        watchGallery()
        announce()
        // A finished workout rides on as a free ride on the road until the rider ends it, as after a cool-down outside.
        if var player, !player.isFinished {
            tracker.record(power: metrics.power, interval: player.current, target: player.askedWatts)
            player.observe(power: metrics.power, cadence: metrics.cadence)
            let interval = player.currentIndex
            player.advance()
            if player.currentIndex != interval { cue(.intervalChange) }
            if player.isFinished { workoutPart?.endSec = recorder.seconds }
            self.player = player
        }
        handover?.step()
        if handover?.isDone == true { handover = nil }
        gearCadence.add(metrics.cadence)
        pushTrainer()
        driveFan()
        if recorder.seconds >= 60, recorder.seconds % Self.checkpointSeconds == 0 { onCheckpoint(checkpoint()) }
    }

    /// Puts back what a checkpoint recorded; the rest (the workout, laps, the event) follows in `restore(_:)`.
    func restoreRecording(_ checkpoint: RideCheckpoint) {
        recorder = checkpoint.recorder
        distance = checkpoint.distance
        climbed = checkpoint.climbed
        resumes = true
    }

    /// Saves a checkpointed ride as it stood, without riding on.
    func saveAsRidden() {
        guard phase == .ready, resumes else { return }
        phase = .riding
        finish()
    }

    /// Which way to go at the next junction; the road ahead is fixed once it's within sight.
    func setTurn(_ turn: Turn) {
        guard freeRide != nil else { return }
        freeRide?.turn = turn
    }

    var nextTurn: Turn? { freeRide?.turn }

    private func growRoad() {
        guard var ride = freeRide, ride.extendIfNeeded(at: distance) else { return }
        freeRide = ride
        route = ride.route
    }

    func togglePause() {
        guard phase == .riding, watch == nil else { return }
        isPaused.toggle()
        player?.togglePause()
        if isPaused { speed = 0 }
        pushTrainer()
        driveFan()
    }

    func toggleErg() {
        handOver()
        player?.toggleErg()
        pushTrainer()
    }

    /// The rider switched between the road and a target: the trainer eases across from the power they're riding.
    func handOver() {
        guard phase == .riding else { return }
        handover = TrainerHandover(fromWatts: Double(displayPower ?? Int(metrics.power ?? 0)))
    }

    func adjustIntensity(up: Bool) {
        player?.adjustIntensity(by: up ? 0.05 : -0.05)
        pushTrainer()
    }

    func skipInterval() {
        player?.skipInterval()
        pushTrainer()
    }

    /// The interval under way a minute longer; the rest of the workout moves back.
    func extendInterval() {
        player?.extendInterval()
        pushTrainer()
    }

    func finish() {
        guard phase == .riding else { return }
        ticker?.cancel()
        release()
        setCleanView(false)
        phase = .finished
        onCheckpoint(nil)
        guard recorder.seconds >= 60 else { return }
        var activity = recorder.activity(name: event?.name ?? workoutPart?.template.name ?? route.name,
                                         sessionID: plannedSession?.id ?? eventSession?.id, ftp: ftp, profile: profile)
        activity.eventResult = eventResult()
        // Watched on from the line, the activity is the ride to it.
        activity.distanceM = watch != nil ? atFinish.map { $0.distance - $0.startM } ?? ridden : ridden
        activity.elevationM = watch != nil ? atFinish?.climbed ?? climbed : climbed
        if freeRide == nil { activity.routeID = route.id }
        activity.workoutID = workoutPart?.template.id
        activity.laps = lapMarks.isEmpty ? [] : recorder.laps(at: lapMarks)
        if !segments.efforts.isEmpty { activity.segmentEfforts = segments.efforts }
        if !gearChanges.isEmpty { activity.gearChanges = gearChanges }
        // A stand-in left at the fence is judged on the event part; the free ride after it counts toward fitness.
        if let left = eventLeftSec, eventSession != nil, workoutPart == nil {
            activity.sessionTSS = recorder.load(over: 0..<left, ftp: ftp, profile: profile)
        }
        if let part = workoutPart {
            let span = part.startSec..<(part.endSec ?? recorder.seconds)
            // Free riding round the workout counts toward fitness; the plan judges the session on the workout alone.
            if span != 0..<recorder.seconds { activity.sessionTSS = recorder.load(over: span, ftp: ftp, profile: profile) }
            let power = recorder.power[span.clamped(to: 0..<recorder.power.count)]
            if let test = part.template.test {
                let heart = Array(recorder.heartRate[span.clamped(to: 0..<recorder.heartRate.count)])
                testResults = test.results(from: Array(power), weightKg: profile.weightKg, heartRate: heart)
                suggestedFTP = test.ftp(from: Array(power))
                suggestedThresholdHR = test.thresholdHeartRate(power: Array(power), heartRate: heart)
            }
            compliance = tracker.compliance(actualTSS: activity.sessionTSS ?? activity.tss,
                                            plannedTSS: part.session?.plannedTSS ?? part.template.tss(for: .indoor),
                                            timeInZone: TrainingSummary.timeInZones(power: power, ftp: ftp))
            if part.session != nil { activity.compliance = compliance }
        }
        savedActivity = activity
        onFinish(activity)
    }

    func acceptSuggestedFTP() {
        guard let suggestedFTP, !acceptedFTP else { return }
        acceptedFTP = true
        onAcceptFTP(suggestedFTP)
        suggestedThresholdHR.map(onAcceptThresholdHR)
    }

    func discard() {
        ticker?.cancel()
        release()
        phase = .finished
        onCheckpoint(nil)
    }

    private func release() {
        apply(director.commands(for: .released, feel: .off))
        fan?.rideEnded()
    }

    /// ERG holds the workout's target and never hears the road; off ERG, on an all-out step or with the cadence
    /// collapsed the trainer rides the road (gradient, surface and draft). The road feel plays either way.
    func pushTrainer() {
        if watch != nil { return apply(director.commands(for: Self.watchingResistance, feel: .off)) }
        let road = TrainerDirector.Road(grade: feel.roadGrade(on: route, at: distance), crr: surface.crr, draft: draft, feel: feel,
                                        gear: gears.gear, cadence: gearCadence.value ?? metrics.cadence, massKg: physics.massKg)
        let wanted = TrainerDirector.control(player: player, road: road, paused: isPaused)
        let control = handover?.shape(wanted) ?? wanted
        trainer.pausePowerMatch(player?.pausesPowerMatch ?? false)
        apply(director.commands(for: control, feel: isPaused ? .off : feel.roadFeel(on: surface, speed: speed)))
    }

    func apply(_ commands: [TrainerCommand]) {
        for command in commands {
            switch command {
            case .targetPower(let watts): trainer.setTargetPower(watts)
            case .simulation(let grade, let crr): trainer.setSimulation(grade: grade, crr: crr)
            case .draft(let share): trainer.setDraft(share)
            case .roadFeel(let feel): trainer.setRoadFeel(feel)
            }
        }
    }

    /// A route's group is the same all day and changes from one day to the next (FNV-1a of its id and the day; Swift's
    /// own hashes change per launch).
    static func seed(for id: String, on day: Date) -> UInt64 {
        let days = Int(day.timeIntervalSinceReferenceDate / 86400)
        return "\(id)|\(days)".utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }
}
