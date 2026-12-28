// Components/TrainerFeelViews.swift
// Zephyr
//
// The trainer feel from Settings and the ride's controls (difficulty, descent feel, steady climb, virtual shifting), and
// the virtual gear shifter. Only the trainer's resistance in SIM changes, never speed, climbing recorded or the load.

import SwiftUI
import ZephyrKit

/// Settings' trainer section: the defaults every ride starts with, each with its default and range.
struct TrainerFeelSection: View {
    @AppStorage(ZephyrPreferences.Key.trainerDifficulty) private var difficulty = TrainerFeel.defaultDifficulty
    @AppStorage(ZephyrPreferences.Key.descentFeel) private var descents = TrainerFeel.defaultDescentShare
    @AppStorage(ZephyrPreferences.Key.steadyClimb) private var steadyClimb = false
    @AppStorage(ZephyrPreferences.Key.virtualShifting) private var virtualShifting = false

    var body: some View {
        Section {
            TrainerFeelSlider(title: "Trainer difficulty", value: $difficulty, defaultValue: TrainerFeel.defaultDifficulty)
            TrainerFeelSlider(title: "Descent feel", value: $descents, defaultValue: TrainerFeel.defaultDescentShare)
            Toggle("Steady climb", isOn: $steadyClimb)
            Toggle("Virtual shifting", isOn: $virtualShifting)
        } header: {
            Text("Trainer")
        } footer: {
            Text(Self.footer)
        }
    }

    static let footer = "These shape only how the trainer resists when it rides the road (SIM). Your speed, the climbing "
        + "recorded, ERG targets and training load never change. Trainer difficulty is the share of each climb you feel, "
        + "0% to 100%. Descent feel is the share of a descent kept, never steeper than −2%, so there's always something "
        + "to push. Steady climb evens out short spikes over about 200 m. Virtual shifting gives 24 gears for trainers "
        + "without a real gear change: shift with - and =, the ride's controls or a controller (Trainer and sensors)."
}

/// A 0–100% setting in 5% steps, saying its value and its default.
struct TrainerFeelSlider: View {
    let title: String
    @Binding var value: Double
    let defaultValue: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                Text(title)
                Spacer()
                Text(Self.percent(value)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            Slider(value: $value, in: 0...1, step: 0.05) {
                Text(title)
            } minimumValueLabel: {
                Text("0%").font(.monoCaption)
            } maximumValueLabel: {
                Text("100%").font(.monoCaption)
            }
            Text("Default \(Self.percent(defaultValue))").font(.caption).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue("\(Self.percent(value)), default \(Self.percent(defaultValue))")
        .accessibilityAdjustableAction { direction in
            value = min(1, max(0, value + (direction == .increment ? 0.05 : -0.05)))
        }
    }

    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}

/// The trainer feel from the ride's controls: changed mid-ride and kept for the next one.
struct TrainerFeelMenu: View {
    let ride: ZephyrRideSession

    var body: some View {
        Menu {
            Picker("Trainer difficulty", selection: binding(\.difficulty)) {
                ForEach(Self.steps, id: \.self) { Text(Self.title($0, default: TrainerFeel.defaultDifficulty)).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("Descent feel", selection: binding(\.descentShare)) {
                ForEach(Self.steps, id: \.self) { Text(Self.title($0, default: TrainerFeel.defaultDescentShare)).tag($0) }
            }
            .pickerStyle(.menu)
            Toggle(isOn: Binding(get: { ride.feel.steadyClimb }, set: { update(\.steadyClimb, $0) })) {
                Label("Steady climb", systemImage: "chart.line.flattrend.xyaxis")
            }
            Toggle(isOn: Binding(get: { ride.feel.virtualShifting }, set: { update(\.virtualShifting, $0) })) {
                Label("Virtual shifting", systemImage: "gearshape.2")
            }
        } label: {
            GlassIcon(symbol: "dial.medium", tint: nil, isOn: false, size: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Trainer feel")
        .accessibilityValue("Difficulty \(TrainerFeelSlider.percent(ride.feel.difficulty))")
    }

    /// The menu's steps, 0–100%; a value set finer in Settings shows as the nearest.
    static let steps: [Double] = [0, 0.25, 0.5, 0.75, 1]

    static func title(_ step: Double, default value: Double) -> String {
        TrainerFeelSlider.percent(step) + (step == value ? " (default)" : "")
    }

    private func binding(_ key: WritableKeyPath<TrainerFeel, Double>) -> Binding<Double> {
        Binding(get: { Self.steps.min { abs($0 - ride.feel[keyPath: key]) < abs($1 - ride.feel[keyPath: key]) } ?? 0.5 },
                set: { update(key, $0) })
    }

    private func update<Value>(_ key: WritableKeyPath<TrainerFeel, Value>, _ value: Value) {
        var feel = ride.feel
        feel[keyPath: key] = value
        ride.setFeel(feel)
    }
}

/// Shift down, the gear, shift up: in the ride's controls while virtual gears set the trainer.
struct GearShifter: View {
    let gear: Int
    let shift: (_ up: Bool) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            GlassIconButton(symbol: "chevron.down", label: "Shift to an easier gear") { shift(false) }
            Text("\(gear)")
                .font(.metric)
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .frame(minWidth: 36)
                .accessibilityLabel("Gear \(gear) of \(VirtualGears.count)")
            GlassIconButton(symbol: "chevron.up", label: "Shift to a harder gear") { shift(true) }
        }
    }
}

#Preview("Trainer feel settings") {
    Form { TrainerFeelSection() }
        .formStyle(.grouped)
        .frame(width: 480, height: 420)
}

#Preview("Gear shifter") {
    GearShifter(gear: 12) { _ in }
        .padding()
        .background(Theme.World.sky)
}
