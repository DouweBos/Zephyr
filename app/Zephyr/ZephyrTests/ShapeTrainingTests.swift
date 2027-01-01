import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// "Shape your training": nudges go through `handle(_:)`, re-plan from today and say what changed. Renders to
/// `build/snapshots/nudges/`.
@MainActor
struct ShapeTrainingTests {
    @Test func applyingNudgesReplansFromTodayAndClearingGoesBack() async {
        let app = AppSession.mock()
        let today = Calendar.training.startOfDay(for: app.training.now())
        let past = app.training.currentWeek?.sessions.filter { $0.date < today } ?? []
        app.shaping.load(app.training.profile)
        app.shaping.stepAmount(.threshold, by: 2)
        app.shaping.stepAmount(.vo2max, by: -2)
        app.shaping.stepIntensity(.threshold, by: -1)
        #expect(app.shaping.isDirty)
        await app.handle(.applyNudges)
        #expect(app.training.profile.trainingBias?.amount(.threshold) == 2)
        #expect(app.training.profile.trainingBias?.nudges.values.allSatisfy { $0.until != nil } == true, "this block by default")
        #expect(app.shaping.changes?.allSatisfy { $0.date >= today } == true)
        #expect(app.training.currentWeek?.sessions.filter { $0.date < today } == past, "the past is never rewritten")
        #expect(app.toast != nil && !app.shaping.isDirty)
        await app.handle(.clearNudges)
        #expect(app.training.profile.trainingBias == nil)
    }

    @Test func untilChangedKeepsNudgesOpenEnded() async {
        let app = AppSession.mock()
        app.shaping.load(app.training.profile)
        app.shaping.stepAmount(.strength, by: -1)
        app.shaping.setDuration(.untilChanged)
        await app.handle(.applyNudges)
        #expect(app.training.profile.trainingBias?.nudges[.strength]?.until == nil)
        #expect(ShapeTrainingModel.summary(of: app.training.profile.trainingBias) == "Less strength")
    }

    @Test func signedOutNudgesAskForSignIn() async {
        let app = AppSession.mock()
        await app.account.signOut()
        await app.handle(.applyNudges)
        #expect(app.showsSignIn)
    }

    private static func render(_ view: some View, name: String, size: CGSize, scheme: ColorScheme = .light) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "nudges")
    }

    @Test func theControlAndWhatChangedRender() async throws {
        let app = AppSession.mock()
        app.shaping.load(app.training.profile)
        try Self.render(NavigationStack { ShapeTrainingView(isSheet: true) }.environment(app), name: "shape-before-mac",
                        size: CGSize(width: 620, height: 1500))
        app.shaping.stepAmount(.threshold, by: 2)
        app.shaping.stepAmount(.vo2max, by: -2)
        app.shaping.stepIntensity(.anaerobic, by: 1)
        app.shaping.stepAmount(.strength, by: -1)
        await app.handle(.applyNudges)
        let changes = try #require(app.shaping.changes)
        #expect(!changes.isEmpty)
        try Self.render(NavigationStack { ShapeTrainingView(isSheet: true) }.environment(app), name: "shape-after-mac",
                        size: CGSize(width: 620, height: 2000))
        try Self.render(ScrollView { PlanChangesCard(changes: changes, notes: app.shaping.notes).padding() }.background(Theme.background),
                        name: "changes-iphone", size: CGSize(width: 390, height: 900))
        try Self.render(NavigationStack { ShapeTrainingView(isSheet: true) }.environment(app), name: "shape-iphone-dark",
                        size: CGSize(width: 390, height: 1800), scheme: .dark)
        try Self.render(PlanView().environment(app), name: "plan-shaped-mac", size: CGSize(width: 760, height: 900))
    }

    @Test func optedOutOfStrengthThereIsNoStrengthToNudge() {
        var profile = Fixtures.athlete
        #expect(ShapeTrainingModel.focuses(for: profile) == NudgeFocus.allCases)
        profile.setStrength(false)
        #expect(!ShapeTrainingModel.focuses(for: profile).contains(.strength))
        #expect(ShapeTrainingModel.focuses(for: profile).count == NudgeFocus.allCases.count - 1)
    }
}
