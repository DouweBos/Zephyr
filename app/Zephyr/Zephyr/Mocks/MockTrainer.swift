// Mocks/MockTrainer.swift
// Zephyr
//
// A trainer that rides itself: power chases the ERG target with a little noise, heart rate lags behind.

import Foundation
import Observation
import os
import ZephyrKit

@MainActor
@Observable
final class MockTrainer: TrainerControlling {
    private(set) var state: TrainerState = .idle
    private(set) var devices: [TrainerDevice] = []
    private(set) var metrics = TrainerMetrics()
    private(set) var connectedHeartRate: String?
    @ObservationIgnored private(set) var target: Int?
    @ObservationIgnored private(set) var grade: Double?
    @ObservationIgnored private(set) var crr: Double?
    /// The last road feel asked for, so tests can read it; the mock KICKR can't shake, like the real one.
    @ObservationIgnored private(set) var roadFeel = RoadFeel.off
    var supportsRoadFeel: Bool { false }
    @ObservationIgnored private(set) var draft = 0.0
    /// How often the road was written, so tests can prove ERG never hears it.
    @ObservationIgnored private(set) var simulationWrites = 0
    @ObservationIgnored private(set) var draftWrites = 0
    @ObservationIgnored private var task: Task<Void, Never>?

    init(connected: Bool = false) {
        if connected { connect(Self.kickr) }
    }

    /// Mode changes only (ERG target changes, ERG to SIM), so a live ride's handover reads in `log stream`.
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "MockTrainer")

    static let kickr = TrainerDevice(id: UUID(), name: "KICKR CORE 5A1B", kind: .trainer)
    static let strap = TrainerDevice(id: UUID(), name: "HRM-Pro", kind: .heartRate)

    func startScan() {
        state = .scanning
        devices = [Self.kickr, Self.strap]
    }

    func stopScan() {
        if state == .scanning { state = .idle }
    }

    func connect(_ device: TrainerDevice) {
        if device.kind == .heartRate {
            connectedHeartRate = device.name
            return
        }
        state = .connected(device.name)
        connectedHeartRate = Self.strap.name
        metrics = TrainerMetrics(power: 0, cadence: 0, heartRate: 92, speedKph: 0)
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500 / LaunchOptions.rideSpeed))
                self?.step()
            }
        }
    }

    func disconnect() {
        task?.cancel()
        state = .idle
        connectedHeartRate = nil
    }

    func setTargetPower(_ watts: Int?) {
        if watts != target || grade != nil { Self.log.notice("erg \(watts.map(String.init) ?? "off", privacy: .public) W") }
        target = watts
        grade = nil
    }

    /// Free ride: the mock rider pushes harder uphill and eases off downhill, like a real one.
    func setSimulation(grade: Double, crr: Double) {
        if target != nil || self.grade == nil {
            Self.log.notice("sim \(String(format: "%.1f", grade * 100), privacy: .public)% crr \(crr, privacy: .public)")
        }
        target = nil
        self.grade = grade
        self.crr = crr
        simulationWrites += 1
    }

    func setRoadFeel(_ feel: RoadFeel) {
        roadFeel = feel
    }

    func setDraft(_ share: Double) {
        draft = share
        draftWrites += 1
    }

    /// Holds the reported numbers still, so tests can ride a known effort.
    func simulate(power: Double, cadence: Double = 90) {
        task?.cancel()
        metrics = TrainerMetrics(power: power, cadence: cadence, heartRate: 150, speedKph: (power / 8.5).rounded())
    }

    /// The mock rider's effort on the flat off ERG (`watts <n>` in a ride script).
    var baseWatts = 200.0

    private func step() {
        let goal = Double(target ?? Int(baseWatts + (grade ?? 0) * 1500))
        let power = (metrics.power ?? 0) + (goal - (metrics.power ?? 0)) * 0.35 + Double.random(in: -8...8)
        let hr = (metrics.heartRate ?? 90) + ((95 + power * 0.28) - (metrics.heartRate ?? 90)) / 20
        metrics = TrainerMetrics(power: max(0, power).rounded(), cadence: (88 + Double.random(in: -3...3)).rounded(),
                                 heartRate: hr.rounded(), speedKph: (power / 8.5).rounded())
    }
}
