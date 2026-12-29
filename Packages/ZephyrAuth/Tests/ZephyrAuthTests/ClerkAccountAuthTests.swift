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
