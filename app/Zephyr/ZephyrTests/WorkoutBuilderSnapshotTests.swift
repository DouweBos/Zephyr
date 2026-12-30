import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Renders the workout builder, the swap comparison and a custom workout on the ride's card to
/// `build/snapshots/builder/`, at Mac and iPhone widths.
@MainActor
struct WorkoutBuilderSnapshotTests {
    private static func render(_ view: some View, name: String, size: CGSize, scheme: ColorScheme = .light) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "builder")
    }

    private static let overUnders = CustomWorkout(
        name: "Over-unders", notation: "wu10@45-75 5@~60{Spin it up} 3x(8@95{Settle in}, 2@108, 4@55) cd8@65-40")

    @Test func theBuilderRendersOnMacAndIPhone() async throws {
        let app = AppSession.mock()
        let model = WorkoutBuilderModel(editing: Self.overUnders)
        await model.refreshPreview(app.training)
        try Self.render(WorkoutBuilderView(model: model).environment(app), name: "builder-mac", size: CGSize(width: 720, height: 980))
        try Self.render(WorkoutBuilderView(model: model).environment(app), name: "builder-iphone", size: CGSize(width: 390, height: 844))
        try Self.render(WorkoutBuilderView(model: model).environment(app), name: "builder-iphone-dark", size: CGSize(width: 390, height: 844),
                        scheme: .dark)
    }

    @Test func aSetBlockAndShortRepsRender() async throws {
        let app = AppSession.mock()
        let sets = WorkoutBuilderModel(editing: CustomWorkout(
            name: "Over-unders and 30/30s", notation: "wu10@45-75 3x(2@95{Under}, 1@105{Over}, 4@50) ramp5@70-100 13x(30s@125, 30s@50) cd8@65-40"))
        await sets.refreshPreview(app.training)
        #expect(sets.template?.kindTitle == "VO2max · 30/30")
        try Self.render(WorkoutBuilderView(model: sets).environment(app), name: "builder-set-mac", size: CGSize(width: 720, height: 1700))
        try Self.render(WorkoutBuilderView(model: sets).environment(app), name: "builder-set-iphone", size: CGSize(width: 390, height: 1700))
    }

    @Test func theSwapComparisonRenders() async throws {
        let app = AppSession.mock()
        let vo2 = CustomWorkout(name: "VO2 fives", notation: "wu10 5x(5@112, 4@50) cd8")
        await app.training.saveCustomWorkout(vo2)
        let session = try #require(app.training.upcoming.first { $0.kind.isRide && !$0.isKey })
        let template = try #require(app.training.customWorkout(id: vo2.id)?.template)
        let preview = try #require(await app.training.swapPreview(template, for: session))
        try Self.render(ScrollView { SwapComparisonCard(preview: preview).padding() }.background(Theme.background),
                        name: "swap-comparison-iphone", size: CGSize(width: 390, height: 700))
        try Self.render(CustomSwapSheet(session: session, selectedID: vo2.id).environment(app), name: "swap-sheet-mac",
                        size: CGSize(width: 620, height: 900))
    }

    @Test func aCustomWorkoutRendersOnTheRideCard() async throws {
        let app = AppSession.mock()
        let template = try #require(await app.training.previewWorkout(name: "Over-unders", notation: Self.overUnders.notation)?.workout)
        let player = WorkoutPlayer(template: template, ftp: 260).previewing(at: 603)
        #expect(player.cue == "Spin it up" && player.ergStatus == .freeRide)
        let card = RideWorkoutCard(player: player, steps: template.steps(for: .indoor), ftp: 260, intervalAverage: 172)
            .padding().background(Theme.World.sky)
        try Self.render(card, name: "ride-custom-workout", size: CGSize(width: 800, height: 260), scheme: .dark)
    }
}
