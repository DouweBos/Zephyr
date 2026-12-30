// Components/TrainerCardSettings.swift
// Zephyr
//
// The trainer card's settings for what's connected: road feel on a trainer that shakes the bike, and a power meter's
// zero-offset calibration.

import SwiftUI
import ZephyrKit

/// Road feel on trainers that shake the bike for the surface, and how hard, as Tacx's app offers it.
struct RoadFeelSetting: View {
    let set: (Bool, Double) -> Void
    @State private var isOn: Bool
    @State private var strength: Double

    init(feel: TrainerFeel, set: @escaping (Bool, Double) -> Void) {
        self.set = set
        _isOn = State(initialValue: feel.roadFeel)
        _strength = State(initialValue: feel.roadFeelStrength)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Toggle("Road feel", isOn: Binding(get: { isOn }, set: { on in
                isOn = on
                set(on, strength)
            }))
            Text("The trainer shakes the bike on cobbles, gravel and other rough roads; never a change of resistance.")
                .font(.caption).foregroundStyle(Theme.textSecondary)
            if isOn {
                HStack {
                    Text("Strength").font(.subheadline).foregroundStyle(Theme.textSecondary)
                    Slider(value: Binding(get: { stepIndex }, set: { index in
                        strength = TrainerFeel.roadFeelStrengths[Int(index.rounded())]
                        set(isOn, strength)
                    }), in: 0...Double(TrainerFeel.roadFeelStrengths.count - 1), step: 1)
                    .accessibilityLabel("Road feel strength")
                    .accessibilityValue("\(Int((strength * 100).rounded())) percent")
                    Text("\(Int((strength * 100).rounded()))%").font(.monoCaption).foregroundStyle(Theme.textPrimary)
                        .frame(minWidth: 44, alignment: .trailing)
                }
            }
        }
    }

    private var stepIndex: Double {
        Double(TrainerFeel.roadFeelStrengths.firstIndex { $0 >= strength - 0.01 } ?? TrainerFeel.roadFeelStrengths.count - 1)
    }
}

/// Calibrate on the card: the power meter's zero offset, with the cranks unloaded, and how it went.
struct PowerMeterCalibrationRow: View {
    let calibration: PowerMeterCalibration?
    let calibrate: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
            if calibration == .running { ProgressView().controlSize(.small) }
            Text(message).font(.caption).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading)
            Button("Calibrate", action: calibrate)
                .buttonStyle(.bordered)
                .disabled(calibration == .running)
                .accessibilityLabel("Calibrate the power meter's zero offset")
        }
        .accessibilityElement(children: .contain)
    }

    var message: String { Self.message(calibration) }

    static func message(_ calibration: PowerMeterCalibration?) -> String {
        switch calibration {
        case nil: "Calibrate before you ride: unclip and keep the cranks still."
        case .running: "Calibrating. Keep the cranks still."
        case .done(let offset?): "Calibrated. Zero offset \(offset)."
        case .done(nil): "Calibrated."
        case .failed(.notSupported): "This power meter doesn't calibrate over Bluetooth. Use its own app."
        case .failed(.refused): "The power meter couldn't calibrate. Unclip, keep the cranks still and try again."
        case .failed(.timedOut): "No answer from the power meter. Wake it with a pedal stroke, then try again."
        }
    }

    private var color: Color {
        switch calibration {
        case .done: Theme.success
        case .failed: Theme.warning
        default: Theme.textSecondary
        }
    }
}

#Preview("Trainer card settings") {
    ScrollView {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            TrainerPairingView(trainer: MockTrainer(connected: true, roadFeel: true), roadFeel: TrainerFeel())
            TrainerPairingView(trainer: MockTrainer(connected: true, roadFeel: true), roadFeel: TrainerFeel(roadFeel: false))
            VStack(alignment: .leading) {
                PowerMeterCalibrationRow(calibration: nil) {}
                PowerMeterCalibrationRow(calibration: .running) {}
                PowerMeterCalibrationRow(calibration: .done(offset: 812)) {}
                PowerMeterCalibrationRow(calibration: .failed(.notSupported)) {}
            }
            .card()
        }
        .padding()
    }
    .background(Theme.background)
}
