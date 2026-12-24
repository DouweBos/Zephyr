import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct SettingsTests {
    @Test func emailCodeSignsIn() async {
        let app = AppSession.mock(signedIn: false)
        await app.account.load()
        #expect(app.account.phase == .signedOut)
        await app.account.sendEmailCode("rider@example.com")
        #expect(app.account.awaitingEmailCode)
        await app.account.verifyEmailCode("424242")
        #expect(app.account.isSignedIn)
        #expect(app.account.profile?.email == "rider@example.com")
    }

    @Test func wrongCodeShowsAnError() async {
        let app = AppSession.mock(signedIn: false)
        await app.account.sendEmailCode("rider@example.com")
        await app.account.verifyEmailCode("000000")
        #expect(!app.account.isSignedIn)
        #expect(app.account.error != nil)
    }

    @Test func signOutEndsTheSession() async {
        let app = AppSession.mock(signedIn: true)
        await app.account.load()
        await app.handle(.signOut)
        #expect(app.account.phase == .signedOut)
    }

    @Test func onboardingBuildsAPlan() {
        let app = AppSession.mock(onboarded: false)
        var profile = AthleteProfile()
        profile.focus = .climbing
        profile.weeklyHours = 6
        app.completeOnboarding(profile)
        #expect(!app.showsOnboarding)
        #expect(app.training.onboarded)
        #expect(app.training.currentWeek != nil)
        #expect(app.training.profile.focus == .climbing)
    }

    @Test func fewerHoursLowerTheWeek() {
        let app = AppSession.mock()
        let future = { app.training.plan.weeks.filter { $0.start > .now }.reduce(0) { $0 + $1.plannedTSS } }
        let before = future()
        app.training.updateProfile { $0.weeklyHours = 4 }
        #expect(future() < before)
    }

    @Test func noTrainerMeansNoIndoorSwap() async throws {
        let app = AppSession.mock()
        app.training.updateProfile { $0.hasSmartTrainer = false }
        await app.weather.refresh()
        let candidates = app.training.todaysSessions + app.training.upcoming
        guard let (session, _) = app.weather.flagged(in: candidates, thresholds: app.training.profile.weather).first,
              let week = app.training.week(containing: session) else { return }
        let options = SwapAdvisor.options(for: session, in: week, profile: app.training.profile,
                                          forecast: app.weather.forecast, today: .now)
        #expect(!options.contains(.indoor))
    }
}
