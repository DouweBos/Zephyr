import Testing
@testable import ZephyrKit

@MainActor
struct MockAccountAuthTests {
  private let password = MockAccountAuth.fixturePassword

  @Test func aFixtureUsernameSignsInWithItsPassword() async throws {
    let auth = MockAccountAuth()
    try await auth.signIn(username: " Alex ", password: password)
    #expect(auth.accountID == "mock-alex")
    #expect(auth.profile?.username == "alex")
    #expect(try await auth.token() == "mock-token-mock-alex")
  }

  @Test func wrongPasswordsAreRefusedThenRateLimited() async throws {
    let auth = MockAccountAuth()
    await #expect(throws: AccountAuthError.noSuchUsername) { try await auth.signIn(username: "nobody", password: password) }
    for _ in 0..<MockAccountAuth.attemptsBeforeRateLimit {
      await #expect(throws: AccountAuthError.wrongPassword) { try await auth.signIn(username: "sam", password: "nope") }
    }
    await #expect(throws: AccountAuthError.rateLimited) { try await auth.signIn(username: "sam", password: password) }
    #expect(!auth.isSignedIn)
  }

  @Test func aTakenUsernameIsRefused() async throws {
    let auth = MockAccountAuth()
    await #expect(throws: AccountAuthError.usernameTaken) {
      _ = try await auth.signUp(username: "SAM", password: "long-enough", email: nil)
    }
    await #expect(throws: AccountAuthError.weakPassword(nil)) {
      _ = try await auth.signUp(username: "newrider", password: "short", email: nil)
    }
    #expect(!auth.isSignedIn)
  }

  @Test func signUpWithoutAnEmailSignsInAndCanSignInAgain() async throws {
    let auth = MockAccountAuth()
    #expect(try await auth.signUp(username: "Newrider", password: "long-enough", email: nil) == .signedIn)
    #expect(auth.accountID == "mock-user-newrider")
    #expect(auth.profile?.displayName == "newrider")
    try await auth.signOut()
    try await auth.signIn(username: "newrider", password: "long-enough")
    #expect(auth.accountID == "mock-user-newrider")
  }

  @Test func signUpWithAnEmailWaitsForItsCode() async throws {
    let auth = MockAccountAuth()
    #expect(try await auth.signUp(username: "newrider", password: "long-enough", email: "new@example.com") == .verifyEmail)
    #expect(!auth.isSignedIn)
    await #expect(throws: MockAccountAuth.MockAuthError.self) { try await auth.verifyEmailCode("000000") }
    try await auth.verifyEmailCode(MockAccountAuth.emailCode)
    #expect(auth.profile?.email == "new@example.com")
    #expect(auth.profile?.username == "newrider")
  }

  @Test func passwordResetGoesThroughTheAccountsEmail() async throws {
    let auth = MockAccountAuth()
    await #expect(throws: AccountAuthError.noEmailForReset) {
      try await auth.sendPasswordResetCode(username: MockAccountAuth.usernameOnly.profile.username ?? "")
    }
    await #expect(throws: AccountAuthError.noPendingReset) { try await auth.resetPassword(code: "424242", newPassword: "new-password") }
    try await auth.sendPasswordResetCode(username: "robin")
    try await auth.resetPassword(code: MockAccountAuth.emailCode, newPassword: "new-password")
    #expect(auth.accountID == "mock-robin")
    try await auth.signOut()
    await #expect(throws: AccountAuthError.wrongPassword) { try await auth.signIn(username: "robin", password: password) }
    try await auth.signIn(username: "robin", password: "new-password")
    #expect(auth.isSignedIn)
  }

  @Test func aUsernameAccountSignsInBesideTheOthers() async throws {
    let auth = MockAccountAuth(signedIn: true)
    try await auth.signIn(username: "kit", password: password)
    #expect(auth.accounts.map(\.id) == ["mock-sam", "mock-kit"])
    #expect(try await auth.token(for: "mock-sam") == "mock-token-mock-sam")
    #expect(try await auth.token(for: "mock-kit") == "mock-token-mock-kit")
    #expect(auth.profile?.initials == "K")
  }
}
