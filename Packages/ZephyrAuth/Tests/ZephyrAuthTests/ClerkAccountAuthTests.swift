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
    await #expect(throws: ZephyrAuthError.self) { try await auth.verifyEmailCode("123456") }
  }
}
