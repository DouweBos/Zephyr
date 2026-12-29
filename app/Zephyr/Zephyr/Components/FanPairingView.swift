// Components/FanPairingView.swift
// Zephyr
//
// The smart fan on the Trainer and sensors page: finding and connecting a KICKR Headwind, what it follows in a ride,
// and the curve for that mode.

import SwiftUI
import ZephyrKit

struct FanPairingView: View {
    let fan: FanStore

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Label(title, systemImage: "fan")
                    .font(.cardTitle)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if case .scanning = fan.device.state { ProgressView().controlSize(.small) }
                if let percent = fan.device.percent, fan.isConnected {
                    Text(percent > 0 ? "\(percent)%" : "Off")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityLabel(percent > 0 ? "Fan at \(percent) percent" : "Fan off")
                }
            }
            Text(subtitle).font(.subheadline).foregroundStyle(Theme.textSecondary)
            if fan.isConnected { FanModeSettings(fan: fan) }
            let found = fan.device.devices.filter { $0.name != fan.device.connectedName }
            if !found.isEmpty, !fan.isConnected {
                VStack(spacing: 0) {
                    ForEach(found) { device in
                        Button { fan.device.connect(device) } label: {
                            HStack {
                                Image(systemName: "fan").frame(width: 24).foregroundStyle(Theme.accent)
                                VStack(alignment: .leading) {
                                    Text(device.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                                    Text("Smart fan").font(.caption).foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Text("Connect").font(.subheadline).foregroundStyle(Theme.accent)
                            }
                            .padding(Theme.Spacing.md)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Connect \(device.name), smart fan")
                        if device.id != found.last?.id { Divider() }
                    }
                }
                .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            }
            HStack {
                if fan.isConnected {
                    Button("Disconnect", role: .destructive) { fan.device.disconnect() }
                } else {
                    Button { fan.device.startScan() } label: { Label("Search for fans", systemImage: "magnifyingglass") }
                }
            }
            .buttonStyle(.bordered)
        }
        .card()
        .onDisappear { fan.device.stopScan() }
    }

    private var title: String {
        switch fan.device.state {
        case .connected(let name): name
        case .connecting(let name): "Connecting to \(name)"
        case .scanning: "Searching for fans"
        case .bluetoothOff: "Bluetooth is off"
        case .idle: "No fan connected"
        }
    }

    private var subtitle: String {
        switch fan.device.state {
        case .connected: "Runs through your rides as you choose below, gently while paused, and turns off when the ride ends."
        case .bluetoothOff: "Turn on Bluetooth to connect your fan."
        default: "Switch on your KICKR Headwind and close other apps using it, then search."
        }
    }
}

/// The mode and its curve: speed's on and full points, a percent per heart-rate zone, or a fixed percent.
private struct FanModeSettings: View {
    let fan: FanStore

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Picker("In a ride", selection: Binding(get: { fan.settings.mode }, set: { fan.setMode($0) })) {
                ForEach(FanMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            switch fan.settings.mode {
            case .speed:
                stepper("Off below", \.startKph, in: 0...30, step: 1, unit: "km/h")
                stepper("Full at", \.fullKph, in: 15...80, step: 5, unit: "km/h")
                stepper("Lowest", \.lowestPercent, in: 0...100, step: 5, unit: "%")
            case .heartRate:
                ForEach(HeartRateZones.all, id: \.index) { zone in
                    stepper("Z\(zone.index) \(zone.name)", \.zonePercents[zone.index - 1], in: 0...100, step: 10, unit: "%")
                }
            case .fixed:
                stepper("Speed", \.fixedPercent, in: 0...100, step: 10, unit: "%")
            case .off:
                Text("The fan stays off in rides.").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            if fan.settings.mode != .off { stepper("Paused", \.pausePercent, in: 0...100, step: 5, unit: "%") }
        }
        .font(.subheadline)
    }

    private func stepper(_ title: String, _ key: WritableKeyPath<FanSettings, Int>, in range: ClosedRange<Int>, step: Int,
                         unit: String) -> some View {
        Stepper(value: Binding(get: { fan.settings[keyPath: key] }, set: { update(key, $0) }), in: range, step: step) {
            row(title, value: Self.format(fan.settings[keyPath: key], unit))
        }
        .accessibilityLabel(title)
        .accessibilityValue(Self.format(fan.settings[keyPath: key], unit))
    }

    private func stepper(_ title: String, _ key: WritableKeyPath<FanSettings, Double>, in range: ClosedRange<Double>, step: Double,
                         unit: String) -> some View {
        Stepper(value: Binding(get: { fan.settings[keyPath: key] }, set: { update(key, $0) }), in: range, step: step) {
            row(title, value: Self.format(Int(fan.settings[keyPath: key]), unit))
        }
        .accessibilityLabel(title)
        .accessibilityValue(Self.format(Int(fan.settings[keyPath: key]), unit))
    }

    static func format(_ value: Int, _ unit: String) -> String { unit == "%" ? "\(value)%" : "\(value) \(unit)" }

    private func row(_ title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).font(.monoCaption).foregroundStyle(Theme.textPrimary)
        }
    }

    private func update<Value>(_ key: WritableKeyPath<FanSettings, Value>, _ value: Value) {
        var settings = fan.settings
        settings[keyPath: key] = value
        fan.setSettings(settings)
    }
}

#Preview("Smart fan") {
    let searching = MockFan()
    searching.startScan()
    let connected = MockFan(connected: true)
    connected.setPercent(45)
    return ScrollView {
        VStack {
            FanPairingView(fan: FanStore(device: MockFan(), defaults: nil))
            FanPairingView(fan: FanStore(device: searching, defaults: nil))
            FanPairingView(fan: FanStore(device: connected, defaults: nil))
        }
        .padding()
    }
    .background(Theme.background)
}

#Preview("Smart fan, heart rate") {
    let fan = FanStore(device: MockFan(connected: true), defaults: nil)
    fan.setMode(.heartRate)
    return FanPairingView(fan: fan).padding().background(Theme.background)
}
