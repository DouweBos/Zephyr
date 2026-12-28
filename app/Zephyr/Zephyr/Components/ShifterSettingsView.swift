// Components/ShifterSettingsView.swift
// Zephyr
//
// Hardware shifters in Settings: what's connected, finding a Zwift Click or Play, and which button does what.

import SwiftUI
import ZephyrKit

struct ShifterSettingsView: View {
    let shifters: HardwareShifters

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Label("Shifters", systemImage: "gamecontroller")
                    .font(.cardTitle)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if shifters.zwift.state == .searching { ProgressView().controlSize(.small) }
            }
            Text(Self.guidance).font(.subheadline).foregroundStyle(Theme.textSecondary)
            connected
            Button { shifters.zwift.search() } label: {
                Label("Search for Zwift Click or Play", systemImage: "magnifyingglass")
            }
            .buttonStyle(.bordered)
            if shifters.zwift.state == .bluetoothOff {
                Text("Turn on Bluetooth to find a Zwift Click or Play.").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            Divider()
            ForEach(ShifterAction.allCases, id: \.self) { action in
                Picker(action.title, selection: binding(action)) {
                    Text("None").tag(ControllerButton?.none)
                    ForEach(ControllerButton.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                .pickerStyle(.menu)
            }
            Button("Reset buttons") { shifters.resetBindings() }
                .buttonStyle(.bordered)
                .disabled(shifters.bindings == .standard)
        }
        .card()
        .onDisappear { shifters.zwift.stopSearching() }
    }

    static let guidance = "Shift with a game controller, a Bluetooth remote, a Zwift Click or Play, or - and = on the "
        + "keyboard. Gears change while virtual shifting sets the trainer on the road; in ERG the workout sets the power. "
        + "Zwift's controllers are supported on a best-effort basis."

    @ViewBuilder private var connected: some View {
        let names = shifters.controllers + shifters.zwift.connected
        if names.isEmpty {
            Text("No controller connected").font(.subheadline).foregroundStyle(Theme.textSecondary)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                ForEach(names, id: \.self) { name in
                    Label(name, systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityLabel("\(name), connected")
                }
            }
        }
    }

    private func binding(_ action: ShifterAction) -> Binding<ControllerButton?> {
        Binding(get: { shifters.bindings.button(for: action) }, set: { shifters.bind(action, to: $0) })
    }
}

#Preview("Shifter settings") {
    ScrollView {
        ShifterSettingsView(shifters: HardwareShifters(defaults: nil)).padding()
    }
    .background(Theme.background)
}
