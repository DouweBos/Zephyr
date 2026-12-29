// Mocks/MockTrainer.swift
// Zephyr
//
// A trainer that rides itself: power chases the ERG target with a little noise, heart rate lags behind. A mock power
// meter reads 3% above the trainer (its drivetrain loss) and a mock cadence sensor counts crank turns, both through
// ZephyrKit's `RideSensors` as the real ones are, so power match and the sensor roles can be ridden without hardware.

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
    private(set) var connectedPowerMeter: String?
    private(set) var connectedCadence: String?
    var usesPowerMeter: Bool { sensors.usesPowerMeter }
    private(set) var calibration: CyclingPower.Calibration?
    /// The raw offset the mock meter reports after calibrating, as an Assioma's torque reading.
    static let calibrationOffset = 812
    /// The ERG target the ride asked for, and what the trainer was told after power match.
    @ObservationIgnored private(set) var target: Int?
    @ObservationIgnored private(set) var trainerTarget: Int?
    @ObservationIgnored private(set) var grade: Double?
    @ObservationIgnored private(set) var crr: Double?
    /// The last road feel asked for, so tests can read it; the mock KICKR can't shake, like the real one, unless made
    /// to stand in for a NEO.
    @ObservationIgnored private(set) var roadFeel = RoadFeel.off
    let supportsRoadFeel: Bool
    @ObservationIgnored private(set) var draft = 0.0
    /// How often the road was written, so tests can prove ERG never hears it.
    @ObservationIgnored private(set) var simulationWrites = 0
    @ObservationIgnored private(set) var draftWrites = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var sensors = RideSensors()
    /// The mock's own clock, in ride seconds, so a sped-up ride's dropouts and smoothing run at ride pace.
    @ObservationIgnored private(set) var clock: TimeInterval = 0
    @ObservationIgnored private var trainerPower = 0.0
    @ObservationIgnored private var crank = CrankEvent(revolutions: 0, eventTime: 0)
    /// The rider's noise; a test passes a seed to ride the same numbers every run.
    @ObservationIgnored private var noise: SeededRandom
    /// Off, the power meter stops sending (a flat battery), as `meter off` in a ride script.
    @ObservationIgnored var meterSends = true
    @ObservationIgnored private var preferences: UserDefaults?
    @ObservationIgnored var onDeviceChange: ((TrainerDeviceChange) -> Void)?
    /// Where the mock Mac remembers its trainer; nil keeps nothing between launches.
    @ObservationIgnored private let memory: UserDefaults?

    init(connected: Bool = false, sensors: Bool = false, usesPowerMeter: Bool = true, roadFeel: Bool = false,
         memory: UserDefaults? = nil, seed: UInt64 = .random(in: .min ... .max)) {
        noise = SeededRandom(seed: seed)
        supportsRoadFeel = roadFeel
        self.memory = memory
        self.sensors.usesPowerMeter = usesPowerMeter
        if connected { connect(Self.kickr) }
        if sensors {
            connect(Self.powerMeter)
            connect(Self.cadence)
        }
    }

    /// ERG target changes and every SIM grade written (the director sends only real changes), so a live ride's handover
    /// and trainer feel read in `log stream`.
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "MockTrainer")

    static let kickr = TrainerDevice(id: UUID(), name: "KICKR CORE 5A1B", kind: .trainer)
    static let strap = TrainerDevice(id: UUID(), name: "HRM-Pro", kind: .heartRate)
    static let powerMeter = TrainerDevice(id: UUID(), name: "Assioma DUO 4C2E", kind: .powerMeter)
    static let cadence = TrainerDevice(id: UUID(), name: "Wahoo CADENCE 81F0", kind: .cadence)
    /// The mock meter reads this much more than the trainer, as pedals do above a direct-drive trainer.
    static let drivetrainLoss = 0.03

    func setUsesPowerMeter(_ on: Bool) {
        sensors.usesPowerMeter = on
        preferences?.set(on, forKey: ZephyrPreferences.Key.usesPowerMeter)
        resend()
        publish()
    }

    /// Done a ride-second later with the mock meter's offset; a meter that stopped sending never answers.
    func calibratePowerMeter() {
        guard connectedPowerMeter != nil else { return }
        calibration = .running
        Self.log.notice("calibrate power meter")
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1) / LaunchOptions.rideSpeed)
            guard let self, self.calibration == .running else { return }
            self.calibration = self.meterSends ? .done(offset: Self.calibrationOffset) : .failed(.timedOut)
        }
    }

    /// A mock rider's own suite only: the standard defaults are the real app's, which the mock never reads.
    func usePreferences(_ defaults: UserDefaults) {
        guard defaults != .standard else { return preferences = nil }
        preferences = defaults
        if let on = defaults.object(forKey: ZephyrPreferences.Key.usesPowerMeter) as? Bool { setUsesPowerMeter(on) }
    }

    func startScan() {
        state = .scanning
        devices = [Self.kickr, Self.powerMeter, Self.cadence, Self.strap]
    }

    func stopScan() {
        if state == .scanning { state = .idle }
    }

    func connect(_ device: TrainerDevice) {
        defer { onDeviceChange?(.connected(device)) }
        switch device.kind {
        case .heartRate:
            connectedHeartRate = device.name
            return
        case .powerMeter:
            connectedPowerMeter = device.name
            if case .connected = state { return }
        case .cadence:
            connectedCadence = device.name
            return
        case .trainer:
            memory?.set(true, forKey: BluetoothTrainer.rememberedKey)
        }
        state = .connected(device.kind == .trainer ? device.name : connectedPowerMeter ?? device.name)
        connectedHeartRate = Self.strap.name
        if task == nil { metrics = TrainerMetrics(power: 0, cadence: 0, heartRate: 92, speedKph: 0) }
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500 / LaunchOptions.rideSpeed))
                guard let self else { return }
                self.step()
            }
        }
    }

    var connectedDevices: [TrainerDevice] {
        guard case .connected = state else { return [] }
        return [Self.kickr] + (connectedPowerMeter != nil ? [Self.powerMeter] : []) + (connectedCadence != nil ? [Self.cadence] : [])
    }

    /// The mock's devices get new ids each launch, so they're found again by kind.
    func reconnect(_ devices: [TrainerDevice]) {
        let mine = [Self.kickr, Self.powerMeter, Self.cadence, Self.strap]
        for device in devices { mine.first { $0.kind == device.kind }.map(connect) }
    }

    func reconnectRemembered() {
        if memory?.bool(forKey: BluetoothTrainer.rememberedKey) == true { connect(Self.kickr) }
    }

    func disconnect() {
        memory?.removeObject(forKey: BluetoothTrainer.rememberedKey)
        onDeviceChange?(.forgotten)
        letGo()
    }

    /// Lets go of everything without forgetting the trainer, as another rider taking the Mac would its own sensors.
    private func letGo() {
        task?.cancel()
        task = nil
        state = .idle
        connectedHeartRate = nil
        connectedPowerMeter = nil
        connectedCadence = nil
        calibration = nil
        sensors = RideSensors(usesPowerMeter: sensors.usesPowerMeter)
    }

    func disconnect(_ device: TrainerDevice) {
        switch device.kind {
        case .trainer: letGo()
        case .heartRate: connectedHeartRate = nil
        case .powerMeter:
            connectedPowerMeter = nil
            sensors.forget(.powerMeter)
        case .cadence:
            connectedCadence = nil
            sensors.forget(.cadenceSensor)
        }
    }

    func setTargetPower(_ watts: Int?) {
        let changed = watts != target || grade != nil
        target = watts
        grade = nil
        trainerTarget = sensors.setTarget(watts, at: clock)
        guard changed else { return }
        let matched = trainerTarget.flatMap { $0 == watts ? nil : " (trainer \($0) W)" } ?? ""
        Self.log.notice("erg \(watts.map(String.init) ?? "off", privacy: .public) W\(matched, privacy: .public)")
    }

    var powerMatchPaused: Bool { sensors.matchPaused }

    func pausePowerMatch(_ paused: Bool) {
        guard paused != sensors.matchPaused else { return }
        sensors.pauseMatch(paused)
        resend()
    }

    /// Free ride: the mock rider pushes harder uphill and eases off downhill, like a real one.
    func setSimulation(grade: Double, crr: Double) {
        Self.log.notice("sim \(String(format: "%.1f", grade * 100), privacy: .public)% crr \(crr, privacy: .public)")
        target = nil
        trainerTarget = sensors.setTarget(nil, at: clock)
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

    /// Half a ride second: the trainer moves toward its target, then each paired sensor reports.
    func step() {
        clock += 0.5
        let goal = Double(trainerTarget ?? Int(baseWatts + (grade ?? 0) * 1500))
        trainerPower = max(0, trainerPower + (goal - trainerPower) * 0.35 + Double.random(in: -8...8, using: &noise))
        let rpm = 88 + Double.random(in: -3...3, using: &noise)
        sensors.trainer(power: trainerPower.rounded(), cadence: rpm.rounded(), at: clock)
        // One crank turn a report, timed at the cadence ridden.
        crank = CrankEvent(revolutions: crank.revolutions &+ 1, eventTime: crank.eventTime &+ UInt16((60 / rpm * 1024).rounded()))
        if connectedPowerMeter != nil, meterSends {
            let meter = CyclingPower.Measurement(power: (trainerPower * (1 + Self.drivetrainLoss)).rounded(), crank: crank)
            sensors.powerMeter(meter, at: clock)
        }
        if connectedCadence != nil { sensors.cadenceSensor(.init(crank: crank), at: clock) }
        resend()
        publish()
    }

    private func resend() {
        guard let watts = sensors.resend(at: clock) else { return }
        trainerTarget = watts
        Self.log.notice("power match \(self.target ?? 0, privacy: .public) W → trainer \(watts, privacy: .public) W")
    }

    private func publish() {
        let hr = metrics.heartRate ?? 90, power = metrics.power ?? trainerPower
        metrics = TrainerMetrics(sensors, at: clock, trainer: Self.kickr.name, powerMeter: connectedPowerMeter,
                                 heartRate: (hr + ((95 + power * 0.28) - hr) / 20).rounded(), speedKph: (trainerPower / 8.5).rounded(),
                                 cadenceSensor: connectedCadence, strap: connectedHeartRate)
        metrics.power = metrics.power?.rounded()
        metrics.cadence = metrics.cadence?.rounded()
    }
}
