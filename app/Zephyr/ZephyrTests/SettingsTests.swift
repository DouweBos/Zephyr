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

    @Test func usernameAndPasswordSignIn() async {
        let app = AppSession.mock(signedIn: false)
        await app.account.signIn(username: "alex", password: MockAccountAuth.fixturePassword)
        #expect(app.account.isSignedIn)
        #expect(app.account.profile?.username == "alex")
        #expect(app.account.error == nil)
    }

    @Test func wrongPasswordShowsAnError() async {
        let app = AppSession.mock(signedIn: false)
        await app.account.signIn(username: "alex", password: "wrong")
        #expect(!app.account.isSignedIn)
        #expect(app.account.error == AccountAuthError.wrongPassword.errorDescription)
    }

    @Test func creatingAUsernameAccountSignsIn() async {
        let app = AppSession.mock(signedIn: false)
        await app.account.signUp(username: "newrider", password: "long-enough", email: " ")
        #expect(app.account.isSignedIn)
        #expect(app.account.profile?.displayName == "newrider")

        let withEmail = AppSession.mock(signedIn: false)
        await withEmail.account.signUp(username: "mailrider", password: "long-enough", email: "mail@example.com")
        #expect(withEmail.account.awaitingEmailCode && withEmail.account.codeSentTo == "mail@example.com")
        await withEmail.account.verifyEmailCode(MockAccountAuth.emailCode)
        #expect(withEmail.account.isSignedIn && withEmail.account.profile?.email == "mail@example.com")
    }

    @Test func aTakenUsernameShowsAnError() async {
        let app = AppSession.mock(signedIn: false)
        await app.account.signUp(username: "sam", password: "long-enough", email: "")
        #expect(!app.account.isSignedIn)
        #expect(app.account.error == AccountAuthError.usernameTaken.errorDescription)
    }

    @Test func passwordResetSignsIn() async {
        let app = AppSession.mock(signedIn: false)
        await app.account.sendPasswordResetCode(username: "kit")
        #expect(!app.account.awaitingResetCode)
        #expect(app.account.error == AccountAuthError.noEmailForReset.errorDescription)
        await app.account.sendPasswordResetCode(username: "sam")
        #expect(app.account.awaitingResetCode && app.account.error == nil)
        await app.account.resetPassword(code: MockAccountAuth.emailCode, newPassword: "brand-new-pass")
        #expect(app.account.isSignedIn && !app.account.awaitingResetCode)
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
