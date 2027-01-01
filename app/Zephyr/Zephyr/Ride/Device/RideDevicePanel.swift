// Ride/Device/RideDevicePanel.swift
// Zephyr
//
// The numbers and workout beside or under the world on an upright iPad or an iPhone in a holder: power huge, heart
// rate, cadence and the interval's time left under it, then the workout, the event and the profile ahead.

import SwiftUI
import ZephyrKit

struct RideDevicePanel: View {
    let ride: ZephyrRideSession
    let layout: RideDeviceLayout
    let showsWorld: Bool
    /// The panel's column, pinned so no card lays out wider than it.
    var width: CGFloat?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                RideDeviceNumbers(ride: ride, large: layout == .padPortrait || !showsWorld).hudCard("panel.numbers")
                RideEventSide(ride: ride).hudCard("panel.event")
                // The HUD's workout bar: it reads at a phone's width where the flat view's card doesn't.
                RideWorkoutSection(ride: ride, barStyle: .panel).environment(\.floatsOverWorld, true).hudCard("panel.workout")
                if let cards = ride.shownTurnCards {
                    TurnCards(choice: cards) { ride.setTurn($0) }
                }
                if !showsWorld || layout == .padPortrait {
                    HStack(alignment: .top, spacing: Theme.Spacing.md) {
                        RideProfileCard(ride: ride, height: 72).frame(maxWidth: .infinity).hudCard("panel.profile")
                        if layout == .padPortrait { RideMinimapCard(ride: ride).hudCard("panel.minimap") }
                    }
                }
            }
            .padding(Theme.Spacing.md)
            .frame(width: width)
        }
        .scrollBounceBehavior(.basedOnSize)
        .environment(\.floatsOverWorld, false)
    }
}

/// The holder's numbers, read at a glance from the bars: power largest, then what a rider checks between efforts.
struct RideDeviceNumbers: View {
    let ride: ZephyrRideSession
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                metric("Power", ride.displayPower.map(String.init) ?? "–", "W", size: large ? 112 : 88)
                Spacer(minLength: Theme.Spacing.md)
                if let player = ride.player, !player.isFinished {
                    metric("Interval left", Format.clock(player.timeLeftInInterval), "", size: large ? 56 : 44)
                }
            }
            // One row where it fits, two by two at a phone's width.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.lg) { secondary }
                Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.lg, verticalSpacing: Theme.Spacing.sm) {
                    GridRow { heartRate; cadence }
                    GridRow { speed; time }
                }
            }
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .rideSurface()
    }

    @ViewBuilder private var secondary: some View { heartRate; cadence; speed; time }
    private var heartRate: some View { metric("Heart rate", ride.metrics.heartRate.map { String(Int($0)) } ?? "–", "bpm", size: 34) }
    private var cadence: some View { metric("Cadence", ride.metrics.cadence.map { String(Int($0)) } ?? "–", "rpm", size: 34) }
    private var speed: some View { metric("Speed", String(format: "%.1f", ride.speed * 3.6), "km/h", size: 34) }
    private var time: some View { metric("Time", Format.clock(ride.recorder.seconds), "", size: 34) }

    private func metric(_ label: String, _ value: String, _ unit: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: size, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(Theme.textPrimary)
                if !unit.isEmpty { Text(unit).font(.monoCaption).foregroundStyle(Theme.textSecondary) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) \(value) \(unit)")
    }
}

/// The heat and battery lines over the ride, as the devices need them.
struct RideDeviceBanners: View {
    let monitor: RideDeviceMonitor
    let numbersOnly: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if monitor.showsPacingNote {
                GlassToast(symbol: "gauge.with.dots.needle.33percent", message: "Running at 30 fps for smoother riding", frosted: true)
                    .transition(.opacity)
            }
            if monitor.suggestsNumbersOnly {
                GlassToast(symbol: "thermometer.high", message: "Your device is hot. Numbers only keeps riding with the world off.",
                           tone: .caution, action: .init(symbol: "number", label: "Numbers only", perform: numbersOnly), frosted: true)
            }
            if let message = monitor.battery.message {
                let critical = if case .critical = monitor.battery { true } else { false }
                GlassToast(symbol: critical ? "battery.0percent" : "battery.25percent", message: message,
                           tone: critical ? .negative : .caution, frosted: true)
            }
        }
        .frame(maxWidth: 560)
    }
}

#Preview("Ride on iPhone, holder") {
    let app = AppSession.preview()
    app.startZephyrRide(route: EngineRoutes.all[7])
    if let template = WorkoutLibrary.templates(in: .threshold).first { app.startWorkoutInRide(template) }
    return RideDevicePanel(ride: app.zephyrRide!, layout: .holder, showsWorld: true)
        .environment(app)
        .frame(width: 390, height: 420)
        .background(Theme.background)
}
