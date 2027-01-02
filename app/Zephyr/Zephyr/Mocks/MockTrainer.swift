// Mocks/MockTrainer.swift
// Zephyr
//
// A trainer that rides itself: power chases what the engine's link told it (the ERG target after power match, or the
// road's grade), heart rate lags behind. A mock power meter reads 3% above the trainer (its drivetrain loss) and a mock
// cadence sensor counts crank turns, both into the engine's link as the real ones' bytes would, so power match and
// the sensor roles can be ridden without hardware. Each thing the trainer is told is logged.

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
    private(set) var usesPowerMeter: Bool
    private(set) var calibration: PowerMeterCalibration?
    /// The raw offset the mock meter reports after calibrating, as an Assioma's torque reading.
    static let calibrationOffset = 812
    @ObservationIgnored let link: TrainerLink
    /// The ERG target the ride asked for, and what the trainer was told after power match.
    @ObservationIgnored private(set) var target: Int?
    @ObservationIgnored private(set) var trainerTarget: Int?
    @ObservationIgnored private(set) var grade: Double?
    @ObservationIgnored private(set) var crr: Double?
    /// The last road feel asked for (surface, intensity), so tests can read it; the mock KICKR can't shake, like the
    /// real one, unless made to stand in for a NEO.
    @ObservationIgnored private(set) var roadFeel: (surface: String, intensity: Int) = ("asphalt", 0)
    let supportsRoadFeel: Bool
    @ObservationIgnored private(set) var draft = 0.0
    /// How often the road was written, so tests can prove ERG never hears it.
    @ObservationIgnored private(set) var simulationWrites = 0
    @ObservationIgnored private(set) var draftWrites = 0
    @ObservationIgnored private(set) var powerMatchPaused = false
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The mock's own clock, in ride seconds, so a sped-up ride's dropouts and smoothing run at ride pace.
    @ObservationIgnored private(set) var clock: TimeInterval = 0
    @ObservationIgnored private var trainerPower = 0.0
    @ObservationIgnored private var heartRate = 92.0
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
        self.usesPowerMeter = usesPowerMeter
        link = TrainerLink(usesPowerMeter: usesPowerMeter)
        if connected { connect(Self.kickr) }
        if sensors {
            connect(Self.powerMeter)
            connect(Self.cadence)
        }
    }

    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "MockTrainer")

    static let kickr = TrainerDevice(id: UUID(), name: "KICKR CORE 5A1B", kind: .trainer)
    static let strap = TrainerDevice(id: UUID(), name: "HRM-Pro", kind: .heartRate)
    static let powerMeter = TrainerDevice(id: UUID(), name: "Assioma DUO 4C2E", kind: .powerMeter)
    static let cadence = TrainerDevice(id: UUID(), name: "Wahoo CADENCE 81F0", kind: .cadence)
    /// The mock meter reads this much more than the trainer, as pedals do above a direct-drive trainer.
    static let drivetrainLoss = 0.03

    var linkNow: TimeInterval { clock }

    func setUsesPowerMeter(_ on: Bool) {
        usesPowerMeter = on
        preferences?.set(on, forKey: ZephyrPreferences.Key.usesPowerMeter)
        link.command(["usesPowerMeter": on], now: clock)
        linkAdvanced()
    }

    /// Done a ride-second later with the mock meter's offset; a meter that stopped sending never answers.
    func calibratePowerMeter() {
        guard connectedPowerMeter != nil else { return }
        link.command(["calibration": "running"], now: clock)
        Self.log.notice("calibrate power meter")
        publish()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1) / LaunchOptions.rideSpeed)
            guard let self, self.calibration == .running else { return }
            let answer: Any = self.meterSends ? ["done": Self.calibrationOffset] : "timedOut"
            self.link.command(["calibration": answer], now: self.clock)
            self.publish()
        }
    }

    /// A mock rider's own suite only: the standard defaults are the real app's, which the mock never reads.
    func usePreferences(_ defaults: UserDefaults) {
        guard defaults != .standard else { return preferences = nil }
        preferences = defaults
        if let on = defaults.flag(forKey: ZephyrPreferences.Key.usesPowerMeter) { setUsesPowerMeter(on) }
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
        link.connected(device.kind, name: device.name, characteristics: [])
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
        link.connected(.heartRate, name: Self.strap.name, characteristics: [])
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
        task?.cancel()
        task = nil
        state = .idle
        connectedHeartRate = nil
        connectedPowerMeter = nil
        connectedCadence = nil
        for kind in [TrainerDevice.Kind.trainer, .powerMeter, .cadence, .heartRate] { link.disconnected(kind) }
        publish()
    }

    func disconnect(_ device: TrainerDevice) {
        link.disconnected(device.kind)
        switch device.kind {
        case .trainer: disconnect()
        case .heartRate: connectedHeartRate = nil
        case .powerMeter: connectedPowerMeter = nil
        case .cadence: connectedCadence = nil
        }
    }

    /// Reads what the engine told the trainer: the mock rides to it, and the trainer log says it.
    func linkAdvanced() {
        while link.nextWrite() != nil {}
        for change in link.takeChanges() {
            switch change {
            case let .erg(asked, trainer):
                let changed = asked != target || grade != nil
                (target, trainerTarget, grade) = (asked, trainer, nil)
                guard changed else { continue }
                let matched = trainer.flatMap { $0 == asked ? nil : " (trainer \($0) W)" } ?? ""
                Self.log.notice("erg \(asked.map(String.init) ?? "off", privacy: .public) W\(matched, privacy: .public)")
            case let .sim(grade, crr):
                Self.log.notice("sim \(String(format: "%.1f", grade * 100), privacy: .public)% crr \(crr, privacy: .public)")
                (target, trainerTarget, self.grade, self.crr) = (nil, nil, grade, crr)
                simulationWrites += 1
            case let .draft(share):
                draft = share
                draftWrites += 1
            case let .roadFeel(surface, intensity):
                if roadFeel != (surface, intensity) {
                    Self.log.notice("road feel \(surface, privacy: .public) \(intensity, privacy: .public)")
                }
                roadFeel = (surface, intensity)
            case let .matched(asked, trainer):
                trainerTarget = trainer
                Self.log.notice("power match \(asked, privacy: .public) W → trainer \(trainer, privacy: .public) W")
            }
        }
        publish()
    }

    /// Holds the reported numbers still, so tests can ride a known effort.
    func simulate(power: Double, cadence: Double = 90) {
        task?.cancel()
        clock += 0.5
        link.reading(.trainer, power: power, cadence: cadence, speedKph: (power / 8.5).rounded(), now: clock)
        link.reading(.heartRate, power: 150, cadence: nil, now: clock)
        publish()
    }

    /// The mock rider's effort on the flat off ERG (`watts <n>` in a ride script).
    var baseWatts = 200.0

    /// Half a ride second: the trainer moves toward its target, then each paired sensor reports.
    func step() {
        clock += 0.5
        let goal = Double(trainerTarget ?? Int(baseWatts + (grade ?? 0) * 1500))
        trainerPower = max(0, trainerPower + (goal - trainerPower) * 0.35 + Double.random(in: -8...8, using: &noise))
        let rpm = (88 + Double.random(in: -3...3, using: &noise)).rounded()
        heartRate = (heartRate + ((95 + trainerPower * 0.28) - heartRate) / 20).rounded()
        link.reading(.trainer, power: trainerPower.rounded(), cadence: rpm, speedKph: (trainerPower / 8.5).rounded(), now: clock)
        link.reading(.heartRate, power: heartRate, cadence: nil, now: clock)
        if connectedPowerMeter != nil, meterSends {
            link.reading(.powerMeter, power: (trainerPower * (1 + Self.drivetrainLoss)).rounded(), cadence: rpm, now: clock)
        }
        if connectedCadence != nil { link.reading(.cadence, power: nil, cadence: rpm, now: clock) }
        linkAdvanced()
    }

    private func publish() {
        guard let status = link.status(now: clock) else { return }
        var fresh = TrainerMetrics(status)
        fresh.power = fresh.power?.rounded()
        fresh.cadence = fresh.cadence?.rounded()
        if fresh != metrics { metrics = fresh }
        if status.calibration != calibration { calibration = status.calibration }
        powerMatchPaused = status.matchPaused
    }
}
