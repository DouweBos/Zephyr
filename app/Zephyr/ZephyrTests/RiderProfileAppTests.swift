import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The rider profile on Progress and "Train my limiter", in the mock; cards render to `build/snapshots/profile/`.
@MainActor
struct RiderProfileAppTests {
    @Test func theMockRiderHasACompleteProfile() {
        let profile = AppSession.mock().training.riderProfile
        #expect(profile.scores.count == 4)
        #expect(profile.scores.allSatisfy { (0...100).contains($0.score) })
    }

    @Test func trainMyLimiterIsOffByDefaultAndFollowsTheLimiter() throws {
        let training = AppSession.mock().training
        #expect(!training.trainsLimiter && training.profile.limiterFocus == nil)
        training.setTrainsLimiter(true)
        #expect(training.trainsLimiter)
        #expect(training.profile.limiterFocus == training.riderProfile.limiter?.focus)
        training.setTrainsLimiter(false)
        #expect(!training.trainsLimiter && training.profile.limiterFocus == nil)
    }

    @Test(arguments: [
        ("sprinter", RiderProfile.previewSprinter), ("puncheur", .previewPuncheur), ("climber", .previewClimber),
        ("time-trialist", .previewTimeTrialist), ("allrounder", .previewAllrounder), ("not-enough-data", .previewIncomplete)
    ])
    func theCardRenders(name: String, profile: RiderProfile) throws {
        #expect(profile.isComplete == (name != "not-enough-data"))
        let card = RiderProfileCard(profile: profile, trainsLimiter: name == "climber", onTrainLimiter: { _ in })
            .padding()
            .background(Theme.background)
        let host = NSHostingView(rootView: card.frame(width: 520))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "profile")
    }
}
