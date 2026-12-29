// Components/TrainerPairingView.swift
// Zephyr
//
// Finding and connecting a smart trainer, power meter, cadence sensor and heart-rate strap over Bluetooth, with the
// role each one plays in the ride.

import SwiftUI
import ZephyrKit

struct TrainerPairingView: View {
    let trainer: any TrainerControlling
    /// The rider's road feel, offered once a trainer that shakes the bike is connected; nil where it doesn't apply.
    var roadFeel: TrainerFeel?
    var setRoadFeel: (Bool, Double) -> Void = { _, _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Label(title, systemImage: "dot.radiowaves.left.and.right")
                    .font(.cardTitle)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if case .scanning = trainer.state { ProgressView().controlSize(.small) }
            }
            Text(subtitle).font(.subheadline).foregroundStyle(Theme.textSecondary)
            if isConnected { SensorRoles(trainer: trainer) }
            if trainer.connectedPowerMeter != nil, case .connected = trainer.state {
                Toggle("Use the power meter for ride power",
                       isOn: Binding(get: { trainer.usesPowerMeter }, set: { trainer.setUsesPowerMeter($0) }))
                Text(powerMatchNote).font(.caption).foregroundStyle(Theme.textSecondary)
                PowerMeterCalibrationRow(calibration: trainer.calibration) { trainer.calibratePowerMeter() }
            }
            if let roadFeel, trainer.supportsRoadFeel, isConnected { RoadFeelSetting(feel: roadFeel, set: setRoadFeel) }
            if !trainer.devices.isEmpty {
                VStack(spacing: 0) {
                    ForEach(trainer.devices) { device in
                        DeviceRow(device: device, isConnected: isConnected(device)) { trainer.connect(device) }
                        if device.id != trainer.devices.last?.id { Divider() }
                    }
                }
                .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            }
            HStack {
                Button { trainer.startScan() } label: {
                    Label("Search for devices", systemImage: "magnifyingglass")
                }
                if isConnected { Button("Disconnect", role: .destructive) { trainer.disconnect() } }
            }
            .buttonStyle(.bordered)
        }
        .card()
        .onDisappear { trainer.stopScan() }
    }

    private var isConnected: Bool {
        if case .connected = trainer.state { return true }
        return false
    }

    private var title: String {
        switch trainer.state {
        case .connected(let name): name
        case .connecting(let name): "Connecting to \(name)"
        case .scanning: "Searching"
        case .bluetoothOff: "Bluetooth is off"
        case .idle: "No trainer connected"
        }
    }

    private var subtitle: String {
        switch trainer.state {
        case .connected:
            trainer.connectedHeartRate.map { "ERG ready · heart rate from \($0)" } ?? "ERG ready. Add a heart-rate strap if you have one."
        case .bluetoothOff: "Turn on Bluetooth to connect your trainer."
        default: "Wake your trainer and sensors by pedalling, then search. Zephyr controls the trainer in ERG mode over FTMS."
        }
    }

    private var powerMatchNote: String {
        guard trainer.usesPowerMeter else { return "The trainer's power is recorded; the power meter is paired but not used." }
        let match = trainer.metrics.powerMatch.map { " (\($0 >= 0 ? "+" : "−")\(abs($0)) W now)" } ?? ""
        return "Recorded power and training load come from the power meter. In ERG, power match moves the trainer's target"
            + " so the power meter reads it\(match)."
    }

    private func isConnected(_ device: TrainerDevice) -> Bool {
        switch device.kind {
        case .heartRate: trainer.connectedHeartRate == device.name
        case .powerMeter: trainer.connectedPowerMeter == device.name
        case .cadence: trainer.connectedCadence == device.name
        case .trainer: trainer.state == .connected(device.name)
        }
    }
}

/// Each role in the ride and what fills it: trainer, power, cadence, heart rate.
private struct SensorRoles: View {
    let trainer: any TrainerControlling

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            role("Trainer", symbol: "bicycle", value: trainerName ?? "None, so no ERG")
            role("Power", symbol: "bolt.fill", value: power)
            role("Cadence", symbol: "arrow.triangle.2.circlepath", value: cadence)
            role("Heart rate", symbol: "heart.fill", value: trainer.connectedHeartRate ?? "None")
        }
    }

    /// A power meter alone is the connected device, not a trainer.
    private var trainerName: String? {
        if case .connected(let name) = trainer.state, name != trainer.connectedPowerMeter { return name }
        return nil
    }

    private var power: String {
        if let meter = trainer.connectedPowerMeter, trainer.usesPowerMeter || trainerName == nil { return meter }
        return "Trainer"
    }

    private var cadence: String {
        if let sensor = trainer.connectedCadence { return sensor }
        switch trainer.metrics.cadenceSource {
        case .powerMeter: return trainer.connectedPowerMeter ?? "Power meter"
        default: return "Trainer"
        }
    }

    private func role(_ title: String, symbol: String, value: String) -> some View {
        HStack {
            Label(title, systemImage: symbol).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).foregroundStyle(Theme.textPrimary).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
    }
}

private struct DeviceRow: View {
    let device: TrainerDevice
    let isConnected: Bool
    let connect: () -> Void

    var body: some View {
        Button(action: connect) {
            HStack {
                Image(systemName: symbol)
                    .frame(width: 24)
                    .foregroundStyle(device.kind == .heartRate ? Theme.danger : Theme.accent)
                VStack(alignment: .leading) {
                    Text(device.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Text(kind).font(.caption).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if isConnected {
                    Image(systemName: "checkmark").foregroundStyle(Theme.success)
                } else {
                    Text("Connect").font(.subheadline).foregroundStyle(Theme.accent)
                }
            }
            .padding(Theme.Spacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isConnected ? "\(device.name), \(kind), connected" : "Connect \(device.name), \(kind)")
    }

    private var symbol: String {
        switch device.kind {
        case .trainer: "bicycle"
        case .powerMeter: "bolt.fill"
        case .cadence: "arrow.triangle.2.circlepath"
        case .heartRate: "heart"
        }
    }

    private var kind: String {
        switch device.kind {
        case .trainer: "Smart trainer"
        case .powerMeter: "Power meter"
        case .cadence: "Cadence sensor"
        case .heartRate: "Heart rate"
        }
    }
}

#Preview("Trainer pairing") {
    let searching = MockTrainer()
    searching.startScan()
    return ScrollView {
        VStack {
            TrainerPairingView(trainer: MockTrainer())
            TrainerPairingView(trainer: searching)
            TrainerPairingView(trainer: MockTrainer(connected: true))
        }
        .padding()
    }
    .background(Theme.background)
}

#Preview("Trainer pairing, sensors") {
    let paired = MockTrainer(connected: true, sensors: true)
    paired.startScan()
    return ScrollView {
        VStack {
            TrainerPairingView(trainer: paired)
            TrainerPairingView(trainer: MockTrainer(connected: true, sensors: true, usesPowerMeter: false))
        }
        .padding()
    }
    .background(Theme.background)
}
