import AppKit
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Renders the HUD's panels over the world's sky to `build/snapshots/world/` for a look: the strip, the workout bar, the
/// group and the moments.
@MainActor
struct RideHUDSnapshotTests {
    @Test func theHUDPanelsRender() throws {
        try RideFeatureSnapshotTests.render(RideTopStrip(numbers: .preview).padding(40).background(Theme.World.sky),
                                            name: "ride-hud-strip", size: CGSize(width: 900, height: 200))
        let template = WorkoutLibrary.templates(in: .vo2max)[0]
        let player = WorkoutPlayer(template: template, ftp: 260).previewing(interval: 1, seconds: 95)
        let bars = VStack(spacing: Theme.Spacing.lg) {
            RideWorkoutBar(player: player, ftp: 260, intervalAverage: player.askedWatts)
            RideWorkoutBar(player: player, ftp: 260, intervalAverage: (player.askedWatts ?? 250) * 0.8)
        }
        try RideFeatureSnapshotTests.render(bars.padding(40).background(Theme.World.sky), name: "ride-hud-workout-bar",
                                            size: CGSize(width: 760, height: 460))
        let group = RiderListCard(standings: GroupStanding.pacerPreview, draft: 0.31, draftWatts: 52, pacerGroup: .preview,
                                  ridingOnAeolia: 72, kits: GroupStanding.previewKits, thumbsUp: { _ in })
        try RideFeatureSnapshotTests.render(group.padding(40).background(Theme.World.sky), name: "ride-hud-group",
                                            size: CGSize(width: 420, height: 340))
        let moments = VStack(spacing: Theme.Spacing.lg) {
            RideMomentBanner(symbol: "mountain.2.fill", tint: Theme.danger, eyebrow: "CLIMB", title: "Alpe d'Huez",
                             detail: ClimbMoment(startM: 0, name: "Alpe d'Huez", lengthM: 12_600, averageGrade: 0.081).figures)
            SegmentResultBanner(effort: .preview, previousBest: 380)
            RaceCountdownMoment(label: "3")
        }
        try RideFeatureSnapshotTests.render(moments.padding(40).background(Theme.World.sky), name: "ride-hud-moments",
                                            size: CGSize(width: 480, height: 640))
    }
}
