// Domain/RideViewModel.swift
// Zephyr
//
// One indoor ride: steps the workout every second, keeps the trainer on target in ERG, records, and saves.

import Foundation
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
    private(set) var recorder = RideRecorder()
    private(set) var phase: Phase = .ready
    private(set) var savedActivity: Activity?
    /// Each second's power against the interval it was ridden in; how the workout went once it's saved.
    private(set) var tracker = ComplianceTracker()
    private(set) var compliance: WorkoutCompliance?
    /// Power over the last few seconds, smoothed for display (3 s, as head units show it).
    private(set) var displayPower: Int?
    /// What a test ride measured, shown on the summary.
    private(set) var testResults: [TestResult] = []
    /// The FTP a test points to, offered to the rider rather than applied silently.
    private(set) var suggestedFTP: Double?
    private(set) var acceptedFTP = false
    @ObservationIgnored let trainer: any TrainerControlling
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var director = TrainerDirector()
    @ObservationIgnored private var recent: [Double] = []
    @ObservationIgnored var onFinish: (Activity) -> Void = { _ in }
    @ObservationIgnored var onAcceptFTP: (Double) -> Void = { _ in }
    /// A 20-minute test with heart rate measures threshold HR too, set with its FTP.
    @ObservationIgnored var onAcceptThresholdHR: (Int) -> Void = { _ in }
    private var suggestedThresholdHR: Int?

    @ObservationIgnored private let profile: AthleteProfile

    init(session: PlannedSession?, template: WorkoutTemplate, ftp: Double, profile: AthleteProfile, trainer: any TrainerControlling) {
        let template = profile.asRidden(template)
        self.profile = profile
        self.session = session
        self.template = template
        self.ftp = ftp
        self.trainer = trainer
        player = WorkoutPlayer(template: template, ftp: ftp, variant: .indoor)
    }

    var metrics: TrainerMetrics { trainer.metrics }
    var isTrainerConnected: Bool {
        if case .connected = trainer.state { return true }
        return false
    }

    func start() {
        guard phase == .ready else { return }
        recorder = RideRecorder(startDate: .now)
        phase = .riding
        pushTarget()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        }
    }

    func tick() {
        guard phase == .riding else { return }
        if !player.isPaused {
            recorder.record(power: metrics.power, heartRate: metrics.heartRate, cadence: metrics.cadence, source: metrics.powerSource,
                            devices: metrics.devices)
            recent = (recent + [metrics.power ?? 0]).suffix(3)
            displayPower = Int((recent.reduce(0, +) / Double(recent.count)).rounded())
            tracker.record(power: metrics.power, interval: player.current, target: player.askedWatts)
        }
        player.observe(power: metrics.power, cadence: metrics.cadence)
        player.advance()
        pushTarget()
        if player.isFinished { finish() }
    }

    func skipInterval() {
        player.skipInterval()
        pushTarget()
    }

    func togglePause() {
        player.togglePause()
        pushTarget()
    }

    func toggleErg() {
        player.toggleErg()
        pushTarget()
    }

    func adjustIntensity(up: Bool) {
        player.adjustIntensity(by: up ? 0.05 : -0.05)
        pushTarget()
    }

    func finish() {
        guard phase == .riding else { return }
        ticker?.cancel()
        trainer.setTargetPower(nil)
        phase = .finished
        guard recorder.seconds >= 60 else { return }
        if let test = template.test {
            testResults = test.results(from: recorder.power, weightKg: profile.weightKg, heartRate: recorder.heartRate)
            suggestedFTP = test.ftp(from: recorder.power)
            suggestedThresholdHR = test.thresholdHeartRate(power: recorder.power, heartRate: recorder.heartRate)
        }
        var activity = recorder.activity(name: template.name, sessionID: session?.id, ftp: ftp, profile: profile)
        activity.workoutID = template.id
        compliance = tracker.compliance(actualTSS: activity.tss, plannedTSS: session?.plannedTSS ?? template.tss(for: .indoor),
                                        timeInZone: TrainingSummary.timeInZones(power: recorder.power, ftp: ftp))
        if session != nil { activity.compliance = compliance }
        savedActivity = activity
        onFinish(activity)
    }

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
        ticker?.cancel()
        trainer.setTargetPower(nil)
        phase = .finished
    }

    /// Only writes the control point when the target actually changes; with no road indoors, off ERG is released.
    private func pushTarget() {
        trainer.pausePowerMatch(player.pausesPowerMatch)
        for case .targetPower(let watts) in director.commands(for: TrainerDirector.control(player: player, road: nil)) {
            trainer.setTargetPower(watts)
        }
    }
}
