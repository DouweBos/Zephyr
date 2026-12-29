// Domain/AccountStore+Push.swift
// Zephyr
//
// Push through the Worker: the iPhone registers its Live Activity's token, and the Mac keeps that activity current
// while the phone's link is down.

import Foundation
import ZephyrKit

extension AccountStore {
    /// Debug builds get sandbox APNs tokens; TestFlight and App Store builds production ones.
    static var pushEnvironment: PushEnvironment {
        #if DEBUG
        .sandbox
        #else
        .production
        #endif
    }

    func registerPushToken(_ token: String, kind: PushTokenKind) async {
        guard isSignedIn else { return }
        try? await pushAPI.registerPushToken(token, kind: kind, environment: Self.pushEnvironment)
    }

    /// False once the Worker says the token is gone (the activity ended or belongs to someone else), so it's forgotten.
    func pushCompanion(token: String, _ push: CompanionPushSchedule.Push, now: Date) async -> Bool {
        guard isSignedIn else { return true }
        do {
            switch push {
            case .update(let state, let urgent):
                try await pushAPI.pushCompanion(token: token, end: false, state: state,
                                                date: now.addingTimeInterval(CompanionPushSchedule.numbersEvery * 3), urgent: urgent)
            case .end(let state):
                try await pushAPI.pushCompanion(token: token, end: true, state: state,
                                                date: now.addingTimeInterval(CompanionActivity.finishedLingers), urgent: true)
            }
            return true
        } catch APIError.server(let status, _) where status == 404 || status == 410 {
            return false
        } catch {
            return true
        }
    }
}
