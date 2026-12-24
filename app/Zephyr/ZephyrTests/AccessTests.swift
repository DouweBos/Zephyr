import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct AccessTests {
    @Test func signedOutIsReadOnly() {
        let app = AppSession.mock(onboarded: false, signedIn: false)
        #expect(!app.isSignedIn)
        #expect(!app.showsOnboarding)
        #expect(app.selectedTab == .samplePlans)
        #expect(AppTab.tabs(signedIn: false, compact: true).contains(.samplePlans))
        #expect(AppTab.tabs(signedIn: false, compact: true).contains(.library))
        #expect(!AppTab.tabs(signedIn: false, compact: true).contains(.today))
        #expect(!AppTab.tabs(signedIn: false, compact: false).contains(.plan))
        #expect(!WorkoutLibrary.all.isEmpty)
    }

    @Test func personalActionsAskToSignIn() async throws {
        let app = AppSession.mock(signedIn: false)
        await app.handle(.startRide)
        #expect(app.showsSignIn)
        #expect(app.ride == nil)

        app.showsSignIn = false
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        app.startRide(template: template)
        #expect(app.showsSignIn)
        #expect(app.ride == nil)
    }

    @Test func signingInStartsOnboardingAndSigningOutReturnsToBrowsing() async {
        let app = AppSession.mock(onboarded: false, signedIn: false)
        await app.account.sendEmailCode("rider@example.com")
        await app.account.verifyEmailCode("424242")
        #expect(app.isSignedIn)
        #expect(app.showsOnboarding)
        #expect(app.selectedTab == .today)

        await app.handle(.signOut)
        #expect(!app.isSignedIn)
        #expect(!app.showsOnboarding)
        #expect(app.selectedTab == .samplePlans)
    }

    @Test func startingASamplePlanSignsInThenSeedsOnboarding() async {
        let app = AppSession.mock(onboarded: false, signedIn: false)
        app.startSamplePlan(focus: .climbing, hours: 12)
        #expect(app.showsSignIn)
        #expect(!app.showsOnboarding)

        await app.account.sendEmailCode("rider@example.com")
        await app.account.verifyEmailCode("424242")
        #expect(app.showsOnboarding)
        #expect(app.onboardingSeed.focus == .climbing)
        #expect(app.onboardingSeed.weeklyHours == 12)
    }

    @Test func signedInRidersKeepSamplePlans() {
        #expect(AppTab.tabs(signedIn: true, compact: false).contains(.samplePlans))
        let app = AppSession.mock()
        #expect(app.isSignedIn)
        app.select(.samplePlans)
        app.accountChanged()
        #expect(app.selectedTab == .samplePlans)

        let rider = app.training.profile
        app.startSamplePlan(focus: .sprint, hours: 5)
        #expect(app.showsOnboarding)
        #expect(!app.showsSignIn)
        #expect(app.onboardingSeed.focus == .sprint)
        #expect(app.onboardingSeed.weeklyHours == 5)
        #expect(app.onboardingSeed.ftpOverride == rider.ftpOverride)
        #expect(app.onboardingSeed.availability == rider.availability)
    }
}
