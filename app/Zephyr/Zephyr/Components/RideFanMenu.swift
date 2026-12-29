// Components/RideFanMenu.swift
// Zephyr
//
// The ride's fan control: what the smart fan follows, or a fixed speed, changed mid-ride and kept for the next.

import SwiftUI
import ZephyrKit

struct RideFanMenu: View {
    let fan: FanStore

    var body: some View {
        Menu {
            Picker("Fan", selection: Binding(get: { fan.settings.mode }, set: { fan.setMode($0) })) {
                ForEach(FanMode.allCases.filter { $0 != .fixed }, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.inline)
            Section("Fixed") {
                ForEach(Self.fixedSteps, id: \.self) { percent in
                    Button { fan.setFixedPercent(percent) } label: {
                        let isOn = fan.settings.mode == .fixed && fan.settings.fixedPercent == percent
                        if isOn { Label("\(percent)%", systemImage: "checkmark") } else { Text("\(percent)%") }
                    }
                }
            }
        } label: {
            GlassIcon(symbol: fan.settings.mode == .off ? "fan.slash" : "fan", tint: nil, isOn: fan.settings.mode != .off, size: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Fan")
        .accessibilityValue(value)
    }

    static let fixedSteps = [25, 50, 75, 100]

    private var value: String {
        let percent = fan.device.percent.map { $0 > 0 ? ", \($0)%" : ", off" } ?? ""
        return fan.settings.mode == .fixed ? "Fixed at \(fan.settings.fixedPercent)%" : fan.settings.mode.title + percent
    }
}

#Preview("Ride fan control") {
    let fan = FanStore(device: MockFan(connected: true), defaults: nil)
    return HStack { RideFanMenu(fan: fan) }
        .padding()
        .glass(in: Capsule())
        .padding()
        .background(Theme.World.sky)
}
