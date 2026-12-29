// Components/ShifterSettingsView.swift
// Zephyr
//
// Hardware shifters in Settings: what's connected, finding a Zwift Click or Play, which button does what, and the keys
// a remote that types can do it with.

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
            Divider()
            Text("Keys").font(.rowTitle).foregroundStyle(Theme.textPrimary)
            Text("A remote that types keys, like a camera shutter's volume button, shifts once you choose Set key and press it.")
                .font(.caption).foregroundStyle(Theme.textSecondary)
            ForEach(ShifterAction.allCases, id: \.self) { action in ShifterKeyRow(action: action, shifters: shifters) }
            Button("Reset buttons and keys") { shifters.resetBindings() }
                .buttonStyle(.bordered)
                .disabled(shifters.bindings == .standard)
        }
        .card()
        .onDisappear {
            shifters.zwift.stopSearching()
            shifters.captureKey(for: nil)
        }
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

/// One action's key: Set key waits for the next key typed; a bound key shows with a button to clear it.
private struct ShifterKeyRow: View {
    let action: ShifterAction
    let shifters: HardwareShifters

    var body: some View {
        let key = shifters.bindings.key(for: action), waiting = shifters.capturingKey == action
        HStack {
            Text(action.title).font(.subheadline).foregroundStyle(Theme.textPrimary)
            Spacer()
            Button(waiting ? "Press a key" : key?.title ?? "Set key") { shifters.captureKey(for: waiting ? nil : action) }
                .buttonStyle(.bordered)
                .accessibilityLabel(waiting ? "Waiting for a key for \(action.title)"
                                    : key.map { "\(action.title): \($0.title). Change key" } ?? "Set a key for \(action.title)")
            if key != nil, !waiting {
                Button { shifters.bind(action, toKey: nil) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityLabel("Clear the key for \(action.title)")
            }
        }
    }
}

#Preview("Shifter settings") {
    let shifters = HardwareShifters(defaults: nil)
    shifters.bind(.shiftUp, toKey: .media(.volumeUp))
    shifters.captureKey(for: .shiftDown)
    return ScrollView {
        ShifterSettingsView(shifters: shifters).padding()
    }
    .background(Theme.background)
}
