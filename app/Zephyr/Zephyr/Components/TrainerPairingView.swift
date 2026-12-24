// Components/TrainerPairingView.swift
// Zephyr
//
// Finding and connecting a smart trainer and heart-rate strap over Bluetooth.

import SwiftUI

struct TrainerPairingView: View {
    let trainer: any TrainerControlling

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
            if !trainer.devices.isEmpty {
                VStack(spacing: 0) {
                    ForEach(trainer.devices) { device in
                        DeviceRow(device: device, isConnected: isConnected(device)) { trainer.connect(device) }
                        if device.id != trainer.devices.last?.id { Divider() }
                    }
                }
                .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            }
            if case .connected = trainer.state {
                Button("Disconnect", role: .destructive) { trainer.disconnect() }
                    .buttonStyle(.bordered)
            } else {
                Button { trainer.startScan() } label: {
                    Label("Search for devices", systemImage: "magnifyingglass")
                }
                .buttonStyle(.bordered)
            }
        }
        .card()
        .onDisappear { trainer.stopScan() }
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
        default: "Wake your trainer by pedalling, then search. Zephyr controls it in ERG mode over FTMS."
        }
    }

    private func isConnected(_ device: TrainerDevice) -> Bool {
        switch device.kind {
        case .heartRate: trainer.connectedHeartRate == device.name
        default: trainer.state == .connected(device.name)
        }
    }
}

private struct DeviceRow: View {
    let device: TrainerDevice
    let isConnected: Bool
    let connect: () -> Void

    var body: some View {
        Button(action: connect) {
            HStack {
                Image(systemName: device.kind == .heartRate ? "heart" : "bicycle")
                    .frame(width: 24)
                    .foregroundStyle(device.kind == .heartRate ? Theme.danger : Theme.accent)
                Text(device.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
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
        .accessibilityLabel(isConnected ? "\(device.name), connected" : "Connect \(device.name)")
    }
}

#Preview("Trainer pairing") {
    let searching = MockTrainer()
    searching.startScan()
    return VStack {
        TrainerPairingView(trainer: MockTrainer())
        TrainerPairingView(trainer: searching)
        TrainerPairingView(trainer: MockTrainer(connected: true))
    }
    .padding()
    .background(Theme.background)
}
