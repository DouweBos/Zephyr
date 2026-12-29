import AppKit
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The sign-in sheet's ways in, rendered to `build/snapshots/onboarding/` (`sign-in-*`).
@MainActor
struct SignInSnapshotTests {
    @Test func theSignInSheetRenders() async throws {
        let size = CGSize(width: 460, height: 640)
        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .light ? "light" : "dark"
            try BatchSnapshots.render(SignInView(embedded: true).padding(24).environment(AppSession.mock(signedIn: false)),
                                      name: "sign-in-email-\(suffix)", size: size, scheme: scheme)
            try BatchSnapshots.render(SignInView(embedded: true, method: .username).padding(24)
                .environment(AppSession.mock(signedIn: false)), name: "sign-in-username-\(suffix)", size: size, scheme: scheme)
            try BatchSnapshots.render(SignInView(embedded: true, method: .username, creatingAccount: true).padding(24)
                .environment(AppSession.mock(signedIn: false)), name: "sign-in-create-\(suffix)", size: size, scheme: scheme)
        }
        let wrong = AppSession.mock(signedIn: false)
        await wrong.account.signIn(username: "alex", password: "wrong")
        try BatchSnapshots.render(SignInView(embedded: true, method: .username).padding(24).environment(wrong),
                                  name: "sign-in-wrong-password", size: size)
        let reset = AppSession.mock(signedIn: false)
        await reset.account.sendPasswordResetCode(username: "sam")
        try BatchSnapshots.render(SignInView(embedded: true).padding(24).environment(reset), name: "sign-in-reset", size: size)
    }
}
