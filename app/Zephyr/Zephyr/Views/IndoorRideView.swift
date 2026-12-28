// Views/IndoorRideView.swift
// Zephyr
//
// The indoor ride: target and actual power front and centre, the interval clock, and ERG controls in glass.

import SwiftUI
import ZephyrKit

struct IndoorRideView: View {
    @Environment(AppSession.self) private var app
    let ride: RideViewModel

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch ride.phase {
            case .ready: ready
            case .riding: RidingView(ride: ride)
            case .finished: finished
            }
        }
        .onChange(of: ride.player.currentIndex) { Haptics.play(.step) }
    }

    private var ready: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("INDOOR RIDE").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                        Text(ride.template.name).font(.pageTitle)
                    }
                    Spacer()
                    GlassIconButton(symbol: "xmark", label: "Close") { app.closeRide() }
                }
                HStack(spacing: Theme.Spacing.xl) {
                    MetricTile(label: "Duration", value: Format.clock(ride.player.totalSec))
                    MetricTile(label: "Load", value: Format.tss(ride.template.tss(for: .indoor)))
                    MetricTile(label: "FTP", value: "\(Int(ride.ftp.rounded())) W")
                }
                WorkoutProfileView(steps: ride.template.steps(for: .indoor), height: 80).card()
                TrainerPairingView(trainer: ride.trainer)
                Button { ride.start() } label: {
                    Label(ride.isTrainerConnected ? "Start" : "Start without ERG", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }

    private var finished: some View {
        VStack(spacing: Theme.Spacing.lg) {
            Image(systemName: ride.savedActivity == nil ? "xmark.circle" : "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(ride.savedActivity == nil ? Theme.textSecondary : Theme.success)
            Text(ride.savedActivity == nil ? "Ride discarded" : "Nice work").font(.pageTitle)
            if let activity = ride.savedActivity {
                HStack(spacing: Theme.Spacing.xl) {
                    MetricTile(label: "Time", value: Format.clock(activity.durationSec))
                    MetricTile(label: "Load", value: Format.tss(activity.tss ?? 0))
                    MetricTile(label: "NP", value: Format.watts(activity.normalizedPower))
                    MetricTile(label: "Avg HR", value: activity.avgHeartRate.map { "\(Int($0))" } ?? "–")
                }
                if ride.template.test == nil, let compliance = ride.compliance { ComplianceSummaryView(compliance: compliance) }
                if !ride.testResults.isEmpty { testResults }
            } else {
                Text("Rides under a minute aren't saved.").foregroundStyle(Theme.textSecondary)
            }
            Button("Done") { app.closeRide() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding(Theme.Spacing.xl)
    }
}

extension IndoorRideView {
    var testResults: some View {
        VStack(spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.xl) {
                ForEach(ride.testResults, id: \.label) { result in
                    MetricTile(label: result.label, value: result.formatted)
                }
            }
            ForEach(ride.testResults.compactMap(\.note), id: \.self) { note in
                Text(note).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            if ride.suggestionIsNoise {
                Text("Within test noise of your current \(Int(ride.ftp)) W: no real change.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if let ftp = ride.suggestedFTP {
                Button(ride.acceptedFTP ? "FTP set to \(Int(ftp)) W" : "Set FTP to \(Int(ftp)) W") { ride.acceptSuggestedFTP() }
                    .buttonStyle(.bordered)
                    .disabled(ride.acceptedFTP)
            }
        }
        .card()
    }
}

private struct RidingView: View {
    let ride: RideViewModel
    @State private var confirmingEnd = false

    private var player: WorkoutPlayer { ride.player }

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            topBar
            Spacer(minLength: 0)
            powerBlock
            intervalBlock
            Spacer(minLength: 0)
            WorkoutProfileView(steps: ride.template.steps(for: .indoor), position: player.position, height: 72)
                .padding(.horizontal, Theme.Spacing.xs)
            controls
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: 900)
        .confirmationDialog("End the ride?", isPresented: $confirmingEnd) {
            Button("Save ride") { ride.finish() }
            Button("Discard", role: .destructive) { ride.discard() }
        }
    }

    private var topBar: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ride.template.name).font(.rowTitle)
                    Text("\(Format.clock(player.position)) elapsed · \(Format.clock(player.timeLeft)) to go")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if player.isPaused {
                    Text("PAUSED").font(.sectionLabel).foregroundStyle(Theme.warning)
                } else if player.isErgPaused {
                    Text("ERG OFF").font(.sectionLabel).foregroundStyle(Theme.warning)
                } else if player.ergStatus == .eased {
                    Text("CADENCE LOW · ERG EASED").font(.sectionLabel).foregroundStyle(Theme.warning)
                }
            }
            if let cue = player.cue {
                Label(cue, systemImage: "text.bubble").font(.callout.weight(.medium)).foregroundStyle(Theme.textPrimary)
            }
        }
    }

    private var powerBlock: some View {
        ViewThatFits {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxl) { powerNumbers }
            VStack(spacing: Theme.Spacing.md) { powerNumbers }
        }
    }

    @ViewBuilder private var powerNumbers: some View {
        if player.current?.allOut == true {
            BigNumber(label: "Target", value: "All out", unit: "", color: Theme.zone(1.2))
        } else if player.current?.freeRide == true {
            BigNumber(label: "Target", value: "Free ride", unit: "", color: Theme.textSecondary)
        } else {
            BigNumber(label: "Target", value: player.targetWatts.map(String.init) ?? "–", unit: "W",
                      color: Theme.zone(Double(player.targetWatts ?? 0) / ride.ftp))
        }
        BigNumber(label: "Power", value: ride.displayPower.map(String.init) ?? "–", unit: "W", color: Theme.textPrimary)
        HStack(spacing: Theme.Spacing.xl) {
            BigNumber(label: "Heart rate", value: ride.metrics.heartRate.map { "\(Int($0))" } ?? "–", unit: "bpm",
                      color: Theme.danger, small: true)
            BigNumber(label: "Cadence", value: ride.metrics.cadence.map { "\(Int($0))" } ?? "–", unit: "rpm",
                      color: Theme.textPrimary, small: true)
        }
    }

    private var intervalBlock: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if let current = player.current {
                Text(current.label + (current.cadence.map { " · \($0) rpm" } ?? ""))
                    .font(.cardTitle)
                    .foregroundStyle(Theme.textSecondary)
                Text(Format.clock(player.timeLeftInInterval))
                    .font(.metricLarge)
                    .contentTransition(.numericText(countsDown: true))
                    .accessibilityLabel("\(player.timeLeftInInterval) seconds left in this interval")
            }
            if let next = player.next, let watts = player.nextTargetWatts {
                Text("Next: \(next.label) at \(watts) W for \(Format.clock(next.durationSec))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var controls: some View {
        GlassGroup {
            HStack(spacing: Theme.Spacing.md) {
                GlassIconButton(symbol: "minus", label: "Ease 5 percent") { ride.adjustIntensity(up: false) }
                Text("\(Int((player.intensity * 100).rounded()))%")
                    .font(.monoCaption)
                    .frame(minWidth: 44)
                    .accessibilityLabel("Intensity \(Int((player.intensity * 100).rounded())) percent")
                GlassIconButton(symbol: "plus", label: "Harder 5 percent") { ride.adjustIntensity(up: true) }
                Divider().frame(height: 28)
                GlassIconButton(symbol: player.isPaused ? "play.fill" : "pause.fill",
                                label: player.isPaused ? "Resume" : "Pause") { ride.togglePause() }
                GlassIconButton(symbol: "bolt.slash", label: player.isErgPaused ? "Resume ERG" : "Pause ERG",
                                isOn: player.isErgPaused) { ride.toggleErg() }
                GlassIconButton(symbol: "forward.end.fill", label: "Skip interval") { ride.skipInterval() }
                Divider().frame(height: 28)
                GlassIconButton(symbol: "stop.fill", label: "End ride", tint: Theme.danger) { confirmingEnd = true }
            }
            .padding(Theme.Spacing.sm)
            .glass(in: Capsule())
        }
    }
}

private struct BigNumber: View {
    let label: String
    let value: String
    let unit: String
    let color: Color
    var small = false

    var body: some View {
        VStack(spacing: 0) {
            Text(label.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(small ? .metric : .metricHero)
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
                Text(unit).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Indoor ride, ready") {
    let app = AppSession.preview()
    let ride = RideViewModel(session: nil, template: WorkoutLibrary.templates(in: .sweetSpot)[0], ftp: 265,
                             profile: Fixtures.athlete, trainer: MockTrainer())
    return IndoorRideView(ride: ride).environment(app)
}

#Preview("Indoor ride, riding") {
    let app = AppSession.preview()
    let ride = RideViewModel(session: nil, template: WorkoutLibrary.templates(in: .vo2max)[0], ftp: 265,
                             profile: Fixtures.athlete, trainer: MockTrainer(connected: true))
    ride.start()
    return IndoorRideView(ride: ride).environment(app)
}
