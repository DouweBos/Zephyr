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
    /// Power over the last few seconds, smoothed for display (3 s, as head units show it).
    private(set) var displayPower: Int?
    /// What a test ride measured, shown on the summary.
    private(set) var testResults: [TestResult] = []
    /// The FTP a test points to, offered to the rider rather than applied silently.
    private(set) var suggestedFTP: Double?
    private(set) var acceptedFTP = false
    @ObservationIgnored let trainer: any TrainerControlling
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var lastTarget: Int?
    @ObservationIgnored private var recent: [Double] = []
    @ObservationIgnored var onFinish: (Activity) -> Void = { _ in }
    @ObservationIgnored var onAcceptFTP: (Double) -> Void = { _ in }

    @ObservationIgnored private let profile: AthleteProfile

    init(session: PlannedSession?, template: WorkoutTemplate, ftp: Double, profile: AthleteProfile, trainer: any TrainerControlling) {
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
            recorder.record(power: metrics.power, heartRate: metrics.heartRate, cadence: metrics.cadence)
            recent = (recent + [metrics.power ?? 0]).suffix(3)
            displayPower = Int((recent.reduce(0, +) / Double(recent.count)).rounded())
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
        trainer.setTargetPower(player.isPaused ? nil : player.targetWatts)
        lastTarget = nil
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
            testResults = test.results(from: recorder.power, weightKg: profile.weightKg)
            suggestedFTP = test.ftp(from: recorder.power)
        }
        let activity = recorder.activity(name: template.name, sessionID: session?.id, ftp: ftp, profile: profile)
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
    }

    func discard() {
        ticker?.cancel()
        trainer.setTargetPower(nil)
        phase = .finished
    }

    /// Only writes the control point when the target actually changes.
    private func pushTarget() {
        let target = player.isPaused ? nil : player.targetWatts
        guard target != lastTarget else { return }
        lastTarget = target
        trainer.setTargetPower(target)
    }
}
