import Testing
import ZephyrKit
@testable import ZephyrAuth

@MainActor
struct ClerkAccountAuthTests {
  @Test func unconfiguredIsSignedOutWithNoToken() async throws {
    let auth = ClerkAccountAuth()
    #expect(!auth.isSignedIn)
    #expect(auth.profile == nil)
    #expect(try await auth.token() == nil)
    #expect(auth.accounts.isEmpty)
    #expect(auth.accountID == nil)
    #expect(!auth.allowsSeveralAccounts)
    #expect(try await auth.token(for: "user_1") == nil)
    await #expect(throws: ZephyrAuthError.notConfigured) { try await auth.switchAccount(to: "user_1") }
    await #expect(throws: ZephyrAuthError.self) { try await auth.verifyEmailCode("123456") }
  }

  @Test func anEmptyOrMalformedKeyIsRefusedBeforeClerk() async {
    let auth = ClerkAccountAuth()
    for key in ["", "not-a-key"] {
      await #expect(throws: ZephyrAuthError.notConfigured) { try await auth.configure(publishableKey: key) }
    }
    #expect(!auth.isSignedIn)
    await #expect(throws: ZephyrAuthError.notConfigured) { try await auth.sendEmailCode("rider@example.com") }
    await #expect(throws: ZephyrAuthError.notConfigured) { try await auth.signInWithGoogle() }
  }
}

@MainActor
struct ClerkUsernameTests {
  @Test func usernameFlowsNeedAConfiguredClerk() async {
    let auth = ClerkAccountAuth()
    await #expect(throws: ZephyrAuthError.notConfigured) { try await auth.signIn(username: "sam", password: "zephyr-rides") }
    await #expect(throws: ZephyrAuthError.notConfigured) {
      _ = try await auth.signUp(username: "sam", password: "zephyr-rides", email: nil)
    }
    await #expect(throws: ZephyrAuthError.notConfigured) { try await auth.sendPasswordResetCode(username: "sam") }
    await #expect(throws: AccountAuthError.noPendingReset) { try await auth.resetPassword(code: "123456", newPassword: "x") }
  }

  @Test func clerkErrorCodesMapToTheSheetsWording() {
    #expect(ClerkAccountAuth.mapped(code: "form_password_incorrect", message: nil) == .wrongPassword)
    #expect(ClerkAccountAuth.mapped(code: "form_identifier_not_found", message: nil) == .noSuchUsername)
    #expect(ClerkAccountAuth.mapped(code: "form_identifier_exists", message: nil) == .usernameTaken)
    #expect(ClerkAccountAuth.mapped(code: "too_many_requests", message: nil) == .rateLimited)
    #expect(ClerkAccountAuth.mapped(code: "form_password_pwned", message: "Found in a breach.") == .weakPassword("Found in a breach."))
    #expect(ClerkAccountAuth.mapped(code: "network_error", message: nil) == nil)
  }
}
