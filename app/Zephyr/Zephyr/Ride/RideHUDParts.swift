// Ride/RideHUDParts.swift
// Zephyr
//
// Pieces the ride's HUD over the world and the flat ride view share: the profile ahead and the announcements.

import SwiftUI
import ZephyrKit

/// The road just ahead, Zwift-style, with the workout's intervals and the surface strip, under the ride's name, its lap
/// and the next climb: a card of its own width, so the gradient reads at a glance instead of flattening across the
/// screen.
struct RideProfileCard: View {
    let ride: ZephyrRideSession
    var height: CGFloat = 84
    static let width: CGFloat = 480

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                Text(ride.title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                if ride.lap > 1 { Text("Lap \(ride.lap)").font(.monoCaption).foregroundStyle(Theme.textSecondary) }
                Spacer()
                if let kilometre = ride.climbKilometre {
                    // The board just passed: kilometres to the top and this one's gradient.
                    Text("\(kilometre.kmToGo) km to the top, this km \(Int((kilometre.grade * 100).rounded()))%")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.warning)
                } else if let climb = ride.upcomingClimb {
                    Text("Climb: \(Format.km(climb.lengthM)) at \(Int((climb.averageGrade * 100).rounded()))%")
                        .font(.monoCaption)
                        .foregroundStyle(Theme.warning)
                }
            }
            UpcomingProfileView(route: ride.route, position: position, placements: ride.workout?.placements ?? [], height: height)
            SurfaceStripView(route: ride.route, range: UpcomingProfileView.window(at: position, route: ride.route), height: 4)
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: Self.width)
        .rideSurface()
    }

    /// The ride's distance isn't observed: reading the recorder's once-a-second sample moves the profile with the rider.
    private var position: Double {
        _ = ride.recorder.seconds
        return ride.distance
    }
}

extension View {
    /// The ride's announcements over the top: a level-up as a moment of its own, everything else as a toast.
    func rideAnnouncements(_ ride: ZephyrRideSession) -> some View {
        overlay(alignment: .top) {
            if let announcement = ride.announcement, announcement.kind == .levelUp, let level = announcement.level {
                // A new level is a moment of its own, in the upper third so the road and the numbers stay in view.
                LevelUpMoment(level: level, unlock: announcement.unlock)
                    .padding(.top, 120)
                    .transition(.opacity)
            } else if let announcement = ride.announcement {
                RideAnnouncementToast(announcement: announcement)
                    .padding(.top, Theme.Spacing.lg)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.4), value: ride.announcement)
    }
}

/// The pass under way, then its result at the finish line; one line each in a workout, so intervals keep the eye.
struct RideSegmentCards: View {
    let ride: ZephyrRideSession

    var body: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.sm) {
            if let live = ride.liveSegment {
                SegmentLiveCard(live: live, ghost: ride.ghostDelta(live), compact: ride.isInWorkout)
            }
            if let result = ride.segmentResult {
                SegmentResultBanner(effort: result, previousBest: ride.previousBest(on: result.segmentID, before: result),
                                    compact: ride.isInWorkout)
                    .transition(.opacity)
            }
        }
        .animation(.default, value: ride.segmentResult?.id)
    }
}

/// The workout under way with its interval chart, or a line once it's done and the ride carries on.
struct RideWorkoutSection: View {
    let ride: ZephyrRideSession

    var body: some View {
        if let player = ride.player, player.isFinished {
            Label("Workout done: riding on. End the ride when you're ready.", systemImage: "checkmark.circle.fill")
                .font(.rowTitle)
                .foregroundStyle(Theme.success)
                .padding(Theme.Spacing.md)
                .rideSurface(in: Capsule())
        } else if let player = ride.player, let template = ride.template {
            RideWorkoutCard(player: player, steps: template.steps(for: .indoor), ftp: ride.ftp,
                            intervalAverage: player.currentIndex.flatMap { ride.tracker.averageWatts(in: $0) })
        }
    }
}
