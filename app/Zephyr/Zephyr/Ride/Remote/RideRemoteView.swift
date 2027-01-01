// Ride/Remote/RideRemoteView.swift
// Zephyr
//
// The iPhone as Zephyr Ride's companion, as Zwift Companion is to Zwift: the Mac's ride live (power and the interval,
// the map with the riders round you, the numbers, the profile ahead, the group) and a floating bar to drive it.

import SwiftUI
import ZephyrKit

struct RideRemoteView: View {
    let status: RideRemoteStatus?
    var course: RideRemoteCourse?
    /// The protocol the Mac said hello with, to say which side to update when they differ.
    var macVersion: Int?
    /// The link has dropped and these are the last numbers the Mac sent.
    var isReconnecting = false
    var macName: String?
    /// The Mac's rider is signed in to another account than this phone: the ride shows, its controls don't.
    var isWatchOnly = false
    let send: (RideRemoteCommand) -> Void
    let close: () -> Void
    @State private var showsWorkouts = false

    var body: some View {
        NavigationStack {
            Group {
                if let macVersion, macVersion != RideRemoteCodec.version {
                    incompatible(macVersion)
                } else if let status {
                    content(status)
                } else {
                    waiting
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(status?.title ?? "Ride companion")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: close)
                }
            }
        }
        .tint(Theme.accent)
        .environment(\.companionHost, status?.hostName ?? "Mac")
        // On the bars for the whole ride, so it mustn't dim; finished, the phone may sleep again.
        .keepsScreenAwake(status.map { $0.phase != .finished } ?? false)
        .onChange(of: status) { old, new in
            guard let new, let cue = IntervalCue(from: old, to: new) else { return }
            Haptics.play(cue == .harder ? .warning : .step)
        }
    }

    private var waiting: some View {
        ContentUnavailableView {
            Label("No ride on the Mac", systemImage: "display")
        } description: {
            Text("Open Zephyr Ride on a Mac, or ride on an iPad, on the same network and this becomes its companion.")
        }
    }

    private func incompatible(_ macVersion: Int) -> some View {
        ContentUnavailableView {
            Label("Update Zephyr", systemImage: "arrow.triangle.2.circlepath")
        } description: {
            Text(macVersion < RideRemoteCodec.version
                 ? "Zephyr on the Mac is older than on this iPhone. Update it to use the companion."
                 : "Zephyr on this iPhone is older than on the Mac. Update it to use the companion.")
        }
    }

    private func content(_ status: RideRemoteStatus) -> some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                if status.phase == .finished, let progress = status.progress, progress.isNotable {
                    GlassToast(symbol: progress.symbol, message: progress.headline)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(progress.headline)
                        .onAppear { Haptics.play(.success) }
                }
                if isReconnecting { CompanionReconnecting(macName: macName) }
                if let name = status.riderName {
                    CompanionRiderLine(name: name, isWatchOnly: isWatchOnly, anotherPhoneDrives: status.viewOnly == true)
                } else if status.viewOnly == true {
                    CompanionRiderLine(name: nil, isWatchOnly: true, anotherPhoneDrives: true)
                }
                if status.phase == .finished {
                    // The ride's numbers, not the trainer's: the rider has stopped.
                    if let summary = status.summary { CompanionSummaryCard(summary: summary) }
                } else {
                    riding(status).disabled(isWatchOnly)
                }
            }
            .padding(Theme.Spacing.lg)
        }
        .safeAreaInset(edge: .bottom) {
            if status.phase != .finished, !isWatchOnly {
                CompanionControlBar(status: status, tap: tap,
                                    workouts: { showsWorkouts = true })
                    .disabled(isReconnecting)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.bottom, Theme.Spacing.sm)
            }
        }
        .sheet(isPresented: $showsWorkouts) {
            CompanionWorkoutPicker(todaysWorkout: status.todaysWorkout, inWorkout: status.inWorkout == true) { tap($0, haptic: .step) }
        }
    }

    @ViewBuilder private func riding(_ status: RideRemoteStatus) -> some View {
        CompanionNowCard(status: status)
        if let event = status.event { CompanionEventCard(event: event) { tap($0) } }
        CompanionMapCard(course: course, status: status)
        if let gear = status.gear { CompanionGearCard(gear: gear) { tap(.shift(up: $0)) } }
        CompanionNumbers(status: status)
        if let interval = status.interval {
            RemoteIntervalCard(interval: interval, isErg: status.isErg, steps: course?.setup.steps, position: status.workoutSec)
        }
        CompanionProfileCard(course: course, status: status)
        if let riders = status.riders, !riders.isEmpty {
            RiderListCard(standings: riders, draft: status.draft ?? 0, draftWatts: status.draftWatts, floating: false,
                          pacerGroup: status.pacerGroup, ridingOnAeolia: status.ridingOnAeolia)
        }
        if status.segment != nil || status.segmentResult != nil || status.nextSegment != nil {
            RemoteSegmentCard(live: status.segment, result: status.segmentResult, next: status.nextSegment)
        }
        if let cards = status.junction?.cards, cards.shows {
            TurnCards(choice: cards) { tap(.turn($0)) }
                .environment(\.floatsOverWorld, false)
        }
    }

    private func tap(_ command: RideRemoteCommand, haptic: Haptics.Kind = .tap) {
        Haptics.play(haptic)
        send(command)
    }
}

/// Floats over the iPhone app while a Mac nearby has Zephyr Ride open.
struct RideRemoteBanner: View {
    let status: RideRemoteStatus
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "display").font(.title3).foregroundStyle(Theme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Control your ride on the \(status.hostName)").font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Text(status.title).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let power = status.power {
                    Text("\(power) W").font(.metricSmall).foregroundStyle(Theme.textPrimary)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(Theme.Spacing.md)
            .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Control your ride on the \(status.hostName), \(status.title)")
    }
}

extension RideRemoteStatus {
    static let preview = RideRemoteStatus(
        title: "Over-unders", phase: .riding, power: 262, heartRate: 154, cadence: 91, speed: 33.4, distance: 12_450,
        elapsedSec: 1_520, grade: 0.031,
        interval: .init(label: "Over 105%", targetWatts: 273, secondsLeft: 74, next: "Under 90%", zone: 4, averagePercent: 102),
        junction: .init(name: "Market Square", metres: 640, turn: .left, cards: .preview), isErg: true,
        riders: Array(GroupStanding.preview.prefix(6).dropFirst()), draft: 0.34)
}

#Preview("Ride remote") {
    RideRemoteView(status: .preview, send: { _ in }, close: {})
}

extension RideRemoteStatus {
    /// Riding free in Marit Dahl's group up Windmill Run.
    static let pacerPreview = RideRemoteStatus(
        title: "Windmill Run", phase: .riding, power: 198, heartRate: 141, cadence: 88, speed: 32.4, distance: 8_200,
        elapsedSec: 940, grade: 0.004, riders: GroupStanding.pacerPreview, draft: 0.31, pacerGroup: .preview, ridingOnAeolia: 72)
}

extension RideRemoteStatus {
    /// Free riding up a segment towards the next, with today's ride on offer.
    static var segmentPreview: RideRemoteStatus {
        var status = RideRemoteStatus(title: "Coast Road", phase: .riding, power: 412, heartRate: 161, cadence: 96, speed: 44.8,
                                      distance: 9_800, elapsedSec: 1_210, grade: 0.002, riders: Array(GroupStanding.preview.prefix(5)),
                                      draft: 0.12)
        status.segment = .init(name: "Havenmouth Sprint", kind: .sprint, elapsedSec: 21.6, metresToGo: 180, deltaToRecord: -0.8)
        status.nextSegment = .init(name: "Beacon Hill", kind: .climb, metres: 3_400)
        status.laps = 2
        status.inWorkout = false
        status.todaysWorkout = "Upper Endurance 5×8"
        return status
    }
}

#Preview("Ride remote, segment") {
    RideRemoteView(status: .segmentPreview, send: { _ in }, close: {})
}

#Preview("Ride remote, pacer's group") {
    RideRemoteView(status: .pacerPreview, send: { _ in }, close: {})
}

#Preview("Ride remote, ready") {
    RideRemoteView(status: RideRemoteStatus(title: "Polder Loop", phase: .ready), send: { _ in }, close: {})
}

#Preview("Ride remote, level up") {
    var status = RideRemoteStatus(title: "Polder Ring", phase: .finished, power: nil, speed: 0, distance: 24_300, elapsedSec: 2_700)
    status.progress = .preview
    status.summary = .init(isSaved: true, durationSec: 2_700, distanceM: 24_300, climbedM: 40, tss: 38, normalizedPower: 182)
    return RideRemoteView(status: status, send: { _ in }, close: {})
}

#Preview("Ride remote, no Mac") {
    RideRemoteView(status: nil, send: { _ in }, close: {})
}

#Preview("Ride remote banner") {
    RideRemoteBanner(status: .preview, open: {}).padding().background(Theme.background)
}

extension RideRemoteStatus {
    /// Over-unders round Beech Hills with the group, as the preview Mac sends it with its setup.
    static var companionPreview: RideRemoteStatus {
        var status = RideRemoteStatus.preview
        status.junction = nil
        status.rideID = "preview"
        status.position = 6_000
        status.pack = [5_955, 5_985, 6_012, 6_030, 6_080]
        status.workoutSec = 1_200
        status.inWorkout = true
        status.trainerDifficulty = 50
        return status
    }
}

extension RideRemoteCourse {
    /// Beech Hills with a VO2 workout laid on it, as a Mac's setup.
    static var preview: RideRemoteCourse? {
        guard let route = EngineRoutes.route(id: "beech-hills") else { return nil }
        let steps = WorkoutLibrary.template(id: "vo2-5x4")?.steps(for: .indoor)
        let workout = steps.map { RouteWorkout(steps: $0, ftp: 250, physics: RidePhysics(riderKg: 72), route: route, startM: 2_000) }
        return RideRemoteSetup(route: route, workout: workout, steps: steps).course()
    }
}

#Preview("Ride companion") {
    RideRemoteView(status: .companionPreview, course: .preview, macVersion: RideRemoteCodec.version, send: { _ in }, close: {})
}

#Preview("Ride companion, waiting for the road") {
    RideRemoteView(status: .companionPreview, send: { _ in }, close: {})
}

#Preview("Ride companion, reconnecting") {
    RideRemoteView(status: .companionPreview, course: .preview, isReconnecting: true, macName: "Douwe's MacBook Pro", send: { _ in },
                   close: {})
}

#Preview("Ride companion, older Mac") {
    RideRemoteView(status: .companionPreview, macVersion: 1, send: { _ in }, close: {})
}

#Preview("Ride companion, another rider") {
    var status = RideRemoteStatus.companionPreview
    status.riderName = "Alex Climber"
    return RideRemoteView(status: status, course: .preview, isWatchOnly: true, send: { _ in }, close: {})
}

#Preview("Ride companion, second phone") {
    var status = RideRemoteStatus.companionPreview
    status.viewOnly = true
    return RideRemoteView(status: status, course: .preview, isWatchOnly: true, send: { _ in }, close: {})
}

extension RideRemoteStatus {
    /// The draft's watts at the Mac's speed: only air drag shrinks, so the rider's weight doesn't enter.
    var draftWatts: Double? { draft.map { RidePhysics(riderKg: 75).draftSaving(speed: speed / 3.6, draft: $0) } }
}

extension EnvironmentValues {
    /// What the companion calls the device riding: Mac, iPad or iPhone.
    @Entry var companionHost = "Mac"
}
