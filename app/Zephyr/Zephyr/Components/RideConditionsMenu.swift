// Components/RideConditionsMenu.swift
// Zephyr
//
// The ride's time of day, weather and sound from its controls: a glass button opening a menu, changed mid-ride and
// kept for the next one.

import SwiftUI
import ZephyrKit

struct RideConditionsMenu: View {
    let conditions: RideConditions

    var body: some View {
        Menu {
            Picker("Time of day", selection: Binding(get: { conditions.clock }, set: { conditions.setClock($0) })) {
                ForEach(WorldClock.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("Weather", selection: Binding(get: { conditions.weather }, set: { conditions.setWeather($0) })) {
                ForEach(WorldWeather.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.menu)
            Section("Sound") {
                Picker("Sound", selection: Binding(get: { conditions.sound }, set: { conditions.setSound($0) })) {
                    ForEach(SoundMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Picker("Volume", selection: Binding(get: { Self.step(conditions.volume) }, set: { conditions.setVolume($0) })) {
                    ForEach(Self.volumes, id: \.1) { Text($0.0).tag($0.1) }
                }
                .pickerStyle(.menu)
                .disabled(conditions.isMuted)
            }
        } label: {
            GlassIcon(symbol: conditions.weather.symbol, tint: nil, isOn: false, size: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Time of day, weather and sound")
        .accessibilityValue("\(conditions.clock.title), \(conditions.weather.title), sound \(conditions.sound.title.lowercased())")
    }

    static let volumes: [(String, Double)] = [("Quiet", 0.35), ("Medium", 0.7), ("Full", 1)]

    /// The menu's step nearest a volume set by Settings' slider.
    static func step(_ volume: Double) -> Double {
        volumes.map(\.1).min { abs($0 - volume) < abs($1 - volume) } ?? 0.7
    }
}

#Preview("Ride conditions menu") {
    let conditions = RideConditions(defaults: UserDefaults(suiteName: "preview") ?? .standard)
    conditions.setSound(.chimesOnly)
    return HStack(spacing: Theme.Spacing.md) {
        RideSoundButton(conditions: conditions)
        RideConditionsMenu(conditions: conditions)
    }
    .padding()
    .environment(AppSession.preview())
    .background(Theme.World.cover)
}
