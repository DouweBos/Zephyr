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

    @Test func trainMyLimiterIsOffByDefaultAndFollowsTheLimiter() async throws {
        let app = AppSession.mock()
        let training = app.training
        #expect(!training.trainsLimiter && training.profile.limiterFocus == nil)
        await training.setTrainsLimiter(true)
        #expect(training.trainsLimiter)
        #expect(training.profile.limiterFocus == training.riderProfile.limiter?.focus)
        await training.setTrainsLimiter(false)
        #expect(!training.trainsLimiter && training.profile.limiterFocus == nil)
    }

    @Test func sexInTheProfilePicksTheWomensTable() async {
        let app = AppSession.mock()
        let training = app.training
        #expect(training.profile.sex == nil && training.riderProfile.sex == .male, "men's by default")
        let mens = training.riderProfile.score(.map)?.rawScore ?? 0
        await training.updateProfile { $0.sex = .female }
        #expect(training.riderProfile.sex == .female)
        #expect((training.riderProfile.score(.map)?.rawScore ?? 0) > mens)
    }

    @Test func aHandSetFTPIsStampedAndReadWhenNewerThanTheTwentyMinuteBest() async throws {
        let app = AppSession.mock()
        let training = app.training
        #expect(training.riderProfile.score(.ftp)?.isHandSet == false)
        // The mock's clock is the real one, so the stamp falls between two reads of it.
        let before = training.now()
        await training.updateProfile { $0.ftpOverride = 333 }
        let stamp = try #require(training.profile.ftpSetAt)
        // Dates go to the backend and back in whole seconds.
        #expect(stamp >= before.addingTimeInterval(-1) && stamp <= training.now())
        #expect(training.riderProfile.score(.ftp)?.watts == 333 && training.riderProfile.score(.ftp)?.isHandSet == true)
        await training.updateProfile { $0.ftpOverride = nil }
        #expect(training.profile.ftpSetAt == nil && training.riderProfile.score(.ftp)?.isHandSet == false)
    }

    @Test func trainMyLimiterRunsForTheBlockThenSwitchesOffWithANote() async throws {
        let app = AppSession.mock()
        let training = app.training
        await training.setTrainsLimiter(true)
        // The backend sets the end: the first Monday after the four-week block today is in.
        let until = try #require(training.profile.limiterUntil)
        #expect(until > training.now() && until <= training.now().addingTimeInterval(29 * 86_400))
        #expect(Calendar.training.component(.weekday, from: until) == 2)
        await training.updateProfile { $0.limiterUntil = training.now() }
        await training.refreshPlan()
        #expect(!training.trainsLimiter && training.limiterEnded)
        await training.setTrainsLimiter(true)
        #expect(training.trainsLimiter && !training.limiterEnded, "turning it back on clears the note")
    }

    @Test func trainMyLimiterShowsInShapeYourTrainingToo() async throws {
        let app = AppSession.mock()
        await app.training.updateProfile { $0.limiterEnded = true }
        app.shaping.load(app.training.profile)
        let host = NSHostingView(rootView: NavigationStack { ShapeTrainingView(isSheet: true) }.environment(app)
            .environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: 620, height: 1700)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: "shape-with-limiter", in: "profile")
        await app.training.setTrainsLimiter(true)
        #expect(app.training.trainsLimiter, "one setting: the card and Shape your training share it")
    }

    @Test(arguments: [
        ("sprinter", RiderProfile.previewSprinter), ("puncheur", .previewPuncheur), ("climber", .previewClimber),
        ("time-trialist", .previewTimeTrialist), ("allrounder", .previewAllrounder), ("not-enough-data", .previewIncomplete),
        ("woman-limiter-ended", .previewWoman)
    ])
    func theCardRenders(name: String, profile: RiderProfile) throws {
        #expect(profile.isComplete == (name != "not-enough-data"))
        let card = RiderProfileCard(profile: profile, trainsLimiter: name == "climber",
                                    limiterEnded: name == "woman-limiter-ended", onTrainLimiter: { _ in })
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
