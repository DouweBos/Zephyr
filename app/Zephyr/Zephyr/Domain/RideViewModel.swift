// Domain/RideViewModel.swift
// Zephyr
//
// One indoor ride: the ride engine runs the workout (ERG targets, the recording, compliance, the trainer's commands) with
// no road, ending with the workout; this view model hands it time and the trainer link, and saves what it says.

import Foundation
import RideEngineC
import Observation
import ZephyrKit

@MainActor
@Observable
final class RideViewModel {
    enum Phase: Equatable { case ready, riding, finished }

    let session: PlannedSession?
    let template: WorkoutTemplate
    let ftp: Double
    private(set) var player: WorkoutPlayer
    private(set) var seconds = 0
    private(set) var phase: Phase = .ready
    private(set) var savedActivity: Activity?
    private(set) var compliance: WorkoutCompliance?
    /// Power over the last few seconds, smoothed for display (3 s, as head units show it).
    private(set) var displayPower: Int?
    /// What a test ride measured, shown on the summary.
    private(set) var testResults: [TestResult] = []
    /// The FTP a test points to, offered to the rider rather than applied silently.
    private(set) var suggestedFTP: Double?
    private(set) var acceptedFTP = false
    @ObservationIgnored let trainer: any TrainerControlling
    @ObservationIgnored private let engine: EngineRide
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var revision = -1
    @ObservationIgnored var onFinish: (Activity) -> Void = { _ in }
    @ObservationIgnored var onStart: () -> Void = {}
    @ObservationIgnored var onAcceptFTP: (Double) -> Void = { _ in }
    /// A 20-minute test with heart rate measures threshold HR too, set with its FTP.
    @ObservationIgnored var onAcceptThresholdHR: (Int) -> Void = { _ in }
    private var suggestedThresholdHR: Int?
    @ObservationIgnored private let profile: AthleteProfile

    /// A straight, flat kilometre the indoor ride's physics run on; the trainer never sees it.
    private static let indoorRoad: [String: Any] = [
        "id": "indoor", "name": "Indoor", "isLoop": false,
        "points": [[0.0, 0.0, 0.0, 0.0, 0.0, 0.0], [100_000.0, 100_000.0, 0.0, 0.0, 0.0, 0.0]]
    ]

    init(session: PlannedSession?, template: WorkoutTemplate, ftp: Double, profile: AthleteProfile, trainer: any TrainerControlling) {
        let template = profile.asRidden(template)
        self.profile = profile
        self.session = session
        self.template = template
        self.ftp = ftp
        self.trainer = trainer
        player = WorkoutPlayer(template: template, ftp: ftp, variant: .indoor)
        let setup: [String: Any] = [
            "route": Self.indoorRoad, "startM": 0.0, "ftp": ftp, "kg": profile.weightKg,
            "thresholdHR": Double(profile.thresholdHeartRate ?? 0), "day": Int(Date.now.timeIntervalSinceReferenceDate / 86400),
            "workout": ZephyrRideSession.workout(template, session: session), "waitsForStart": true, "indoor": true
        ]
        guard let engine = EngineRide(setup: setup) else { fatalError("The ride engine refused an indoor ride: \(EngineRide.lastError)") }
        self.engine = engine
        sync()
    }

    var metrics: TrainerMetrics { trainer.metrics }
    var isTrainerConnected: Bool {
        if case .connected = trainer.state { return true }
        return false
    }

    func start() {
        guard phase == .ready else { return }
        command(["do": "start"])
        onStart()
        let dt = 1 / ZephyrRideSession.tickRate
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Int(1000 * dt)))
                self?.tick(dt: dt)
            }
        }
    }

    func tick(dt: Double = 1) {
        guard phase == .riding else { return }
        engine.advance(dt: dt, link: trainer.link, trainerNow: trainer.linkNow, unix: Date.now.timeIntervalSince1970)
        trainer.linkAdvanced()
        sync()
    }

    func skipInterval() { command(["do": "skip"]) }
    func togglePause() { command(["do": "pause"]) }
    func toggleErg() { command(["do": "erg"]) }
    func adjustIntensity(up: Bool) { command(["do": "intensity", "up": up]) }
    func finish() { command(["do": "finish"]) }

    /// The test's FTP is within its noise of the current one: no real change to act on.
    var suggestionIsNoise: Bool {
        suggestedFTP.map { !FitnessTest.isRealChange($0, from: ftp) } ?? false
    }

    func acceptSuggestedFTP() {
        guard let suggestedFTP, !acceptedFTP else { return }
        acceptedFTP = true
        onAcceptFTP(suggestedFTP)
        suggestedThresholdHR.map(onAcceptThresholdHR)
    }

    func discard() {
        guard phase != .finished else { return }
        command(["do": "discard"])
        ticker?.cancel()
        phase = .finished
    }

    private func command(_ command: [String: Any]) {
        engine.command(command)
        engine.advance(dt: 0, link: trainer.link, trainerNow: trainer.linkNow, unix: Date.now.timeIntervalSince1970)
        trainer.linkAdvanced()
        sync()
    }

    private func sync() {
        let n = engine.numbers
        displayPower = n.display_power.isNaN ? nil : Int(n.display_power)
        seconds = Int(n.seconds)
        if Int(n.revision) != revision, let status = engine.status() {
            revision = Int(n.revision)
            if let player = status.player { self.player = player }
            if status.phase == "riding", phase == .ready { phase = .riding }
        }
        for event in engine.takeEvents() where event["type"] as? String == "finished" {
            finished(event["summary"] as? [String: Any])
        }
    }

    /// The workout's end (or Finish): saved when a minute or more was ridden, with its compliance and a test's numbers.
    private func finished(_ summary: [String: Any]?) {
        ticker?.cancel()
        phase = .finished
        guard let summary, let data = try? JSONSerialization.data(withJSONObject: summary),
              let done = try? JSONDecoder().decode(EngineSummary.self, from: data) else { return }
        var activity = done.activity(sessionID: session?.id)
        // Indoors there was no road: no distance or climbing to keep.
        activity.distanceM = nil
        activity.elevationM = nil
        activity.streams?.distance = nil
        activity.streams?.altitude = nil
        activity.workoutID = template.id
        compliance = done.compliance
        if session != nil { activity.compliance = compliance }
        if let test = template.test, let streams = activity.streams {
            let power = streams.power ?? [], heart = streams.heartRate ?? []
            testResults = test.results(from: power, weightKg: profile.weightKg, heartRate: heart)
            suggestedFTP = test.ftp(from: power)
            suggestedThresholdHR = test.thresholdHeartRate(power: power, heartRate: heart)
        }
        savedActivity = activity
        onFinish(activity)
    }
}
