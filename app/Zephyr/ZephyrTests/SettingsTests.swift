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

    @Test func onboardingBuildsAPlan() async {
        let app = AppSession.mock(onboarded: false)
        var profile = AthleteProfile()
        profile.focus = .climbing
        profile.weeklyHours = 6
        await app.completeOnboarding(profile)
        #expect(!app.showsOnboarding)
        #expect(app.training.onboarded)
        #expect(app.training.currentWeek != nil)
        #expect(app.training.profile.focus == .climbing)
    }

    @Test func fewerHoursLowerTheWeek() async {
        let app = AppSession.mock()
        let future = { app.training.plan.weeks.filter { $0.start > .now }.reduce(0) { $0 + $1.plannedTSS } }
        let before = future()
        await app.training.updateProfile { $0.weeklyHours = 4 }
        #expect(future() < before)
    }

    @Test func noTrainerMeansNoIndoorSwap() async throws {
        let app = AppSession.mock()
        await app.training.updateProfile { $0.hasSmartTrainer = false }
        #expect(!app.training.profile.hasSmartTrainer)
        for session in app.training.todaysSessions + app.training.upcoming {
            #expect(!app.training.swapOptions(for: session).contains(.indoor))
        }
    }

    @Test func optingOutOfStrengthDropsWhatsLeftAndEveryOffer() async throws {
        let app = AppSession.mock()
        let today = Calendar.training.startOfDay(for: .now)
        let ahead = { app.training.plan.weeks.flatMap(\.sessions).filter { $0.date >= today } }
        #expect(ahead().contains { $0.kind.isStrength })
        await app.training.updateProfile { $0.setStrength(false) }
        #expect(app.training.profile.strengthPerWeek == 0)
        #expect(!ahead().contains { $0.kind.isStrength && $0.status == .planned })
        let rides = ahead().filter { $0.kind.isRide && $0.status == .planned }
        #expect(!rides.isEmpty && rides.allSatisfy { app.training.actions(for: $0)?.strength == nil })
        for session in rides { #expect(!app.training.swapOptions(for: session).contains { if case .strength = $0 { true } else { false } }) }
        #expect(app.training.todayAnswer?.unplanned?.strengthTemplateId == nil)
        app.startStrength(nil)
        #expect(app.strength == nil)
        // Back on, strength is planned again in the weeks ahead.
        await app.training.updateProfile { $0.setStrength(true, count: 1) }
        #expect(app.training.profile.strengthPerWeek == 1)
        #expect(app.training.plan.weeks.filter { $0.start > today }.allSatisfy { $0.sessions.contains { $0.kind.isStrength } })
    }

    @Test func strengthIsOnOffThenHowManyAndWhere() {
        var profile = Fixtures.athlete
        #expect(profile.plansStrength && profile.strengthPerWeek == 2)
        profile.setStrength(false)
        #expect(!profile.plansStrength && profile.strengthPerWeek == 0)
        profile.setStrength(true, count: 1)
        #expect(profile.strengthPerWeek == 1)
        profile.setStrength(true, count: 5)
        #expect(profile.strengthPerWeek == AthleteProfile.maxStrengthPerWeek)
        #expect(Equipment.allCases.map(\.title) == ["Gym", "Home", "Bodyweight"])
        #expect(StrengthFields.explanation(for: profile).hasPrefix("On easy days"))
        profile.setStrength(false)
        #expect(StrengthFields.explanation(for: profile).hasPrefix("Off:"))
        #expect(TrainingPhase.allCases.allSatisfy { !$0.summary(withStrength: false).localizedCaseInsensitiveContains("strength") })
    }
}
