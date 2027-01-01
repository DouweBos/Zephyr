// Ride/HUD/RideWorldHUD.swift
// Zephyr
//
// The HUD over the world, laid out as a game's: one strip of numbers at the top centre with the workout bar, the line
// and the moments under it; the event, segment and surface top left; the group top right; the profile bottom left, the
// map bottom right and the controls between them. Simple keeps the strip, the workout, the event and the controls.

import SwiftUI
import ZephyrKit

struct RideWorldHUD<Controls: View>: View {
    let ride: ZephyrRideSession
    let layout: RideHUDLayout
    @ViewBuilder let controls: Controls
    @AppStorage("rideShowsGraph") private var showsGraph = false

    /// Below this width the side columns drop under the strip rather than crowd it.
    static var roomyWidth: CGFloat { 1440 }

    var body: some View {
        GeometryReader { proxy in
            let roomy = proxy.size.width >= Self.roomyWidth
            ZStack(alignment: .top) {
                centre
                HStack(alignment: .top) {
                    left
                    Spacer(minLength: Theme.Spacing.md)
                    if layout == .advanced { right }
                }
                // Under the strip, and under the workout bar too when there is one, as the event overlays sit.
                .padding(.top, roomy ? 0 : ride.player == nil ? 132 : 340)
                VStack(spacing: Theme.Spacing.md) {
                    Spacer()
                    bottom
                }
            }
        }
        .padding(Theme.Spacing.lg)
        .rideEventOverlays(ride, topInset: ride.player == nil ? 150 : 340)
    }

    private var centre: some View {
        VStack(spacing: Theme.Spacing.md) {
            RideTopStrip(numbers: RideStripNumbers(ride: ride, showsAverages: layout == .simple))
            RideWorkoutSection(ride: ride)
            RideAnnouncementSlot(ride: ride)
            RideMomentsSlot(ride: ride)
        }
        .frame(maxWidth: .infinity)
    }

    private var left: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            RideEventSide(ride: ride)
            if layout == .advanced {
                if let live = ride.liveSegment {
                    SegmentLiveCard(live: live, ghost: ride.ghostDelta(live), compact: ride.isInWorkout)
                    if let race = ride.headToHead { SegmentHeadToHeadCard(race: race, compact: ride.isInWorkout) }
                }
                SurfaceAnnouncer { ride.stretch }
            }
        }
    }

    @ViewBuilder private var right: some View {
        if !ride.standings.isEmpty {
            RiderListCard(standings: ride.standings, draft: ride.draft, draftWatts: ride.draftWatts, pacerGroup: ride.pacerGroup,
                          ridingOnAeolia: ride.ridingOnAeolia, kits: ride.kitColours,
                          thumbsUp: ride.canGiveThumbsUp ? { ride.thumbsUp(to: $0) } : nil)
        }
    }

    @ViewBuilder private var bottom: some View {
        if layout == .advanced {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: Theme.Spacing.md) {
                    profile
                    Spacer(minLength: 0)
                    centreBottom
                    Spacer(minLength: 0)
                    RideMinimapCard(ride: ride)
                }
                VStack(spacing: Theme.Spacing.md) {
                    centreBottom
                    HStack(alignment: .bottom) {
                        profile
                        Spacer(minLength: Theme.Spacing.md)
                        RideMinimapCard(ride: ride)
                    }
                }
            }
        } else {
            centreBottom
        }
    }

    /// Turn cards sit at the bottom edge, between the profile and the map, so they never cover your rider.
    private var centreBottom: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if let cards = ride.shownTurnCards {
                TurnCards(choice: cards) { ride.setTurn($0) }
            }
            controls
        }
    }

    private var profile: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if Self.showsGraph(toggle: showsGraph, seconds: ride.recorder.seconds) {
                RideGraphPanel(streams: ride.streamsSoFar, width: RideProfileCard.width)
                    .transition(.opacity)
            }
            RideProfileCard(ride: ride, showsGraph: $showsGraph)
        }
        .frame(width: RideProfileCard.width)
        .animation(.easeInOut, value: showsGraph)
    }

    /// The ride's graph over the world: only when asked for, and once it has a few seconds to draw.
    static func showsGraph(toggle: Bool, seconds: Int) -> Bool { toggle && seconds >= 5 }
}

/// The ride's calm line under the strip, or a new level as a moment of its own.
struct RideAnnouncementSlot: View {
    let ride: ZephyrRideSession

    var body: some View {
        VStack {
            if let announcement = ride.announcement, announcement.kind == .levelUp, let level = announcement.level {
                LevelUpMoment(level: level, unlock: announcement.unlock).transition(.opacity)
            } else if let announcement = ride.announcement {
                RideAnnouncementToast(announcement: announcement) { ride.thumbBack() }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.4), value: ride.announcement)
    }
}

#Preview("Ride world HUD") {
    let app = AppSession.preview()
    app.startZephyrRide(route: EngineRoutes.all[7])
    if let template = WorkoutLibrary.templates(in: .threshold).first { app.startWorkoutInRide(template) }
    return RideWorldHUD(ride: app.zephyrRide!, layout: .advanced) { EmptyView() }
        .environment(app)
        .frame(width: 1600, height: 960)
        .background(Theme.World.sky)
}
