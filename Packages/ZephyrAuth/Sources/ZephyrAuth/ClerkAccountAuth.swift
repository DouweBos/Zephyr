import AuthenticationServices
import ClerkKit
import Foundation
import ZephyrKit

/// Clerk behind `AccountAuthenticating`: Sign in with Apple (native on iPhone, web on the Mac), Google in a web
/// authentication session, an emailed code, and a username with a password. The publishable key comes from the Worker's /api/config (or the
/// xcconfig), so nothing is baked in.
@MainActor
public final class ClerkAccountAuth: AccountAuthenticating {
  private var configuredKey: String?
  private var pendingSignIn: SignIn?
  private var pendingSignUp: SignUp?
  private var pendingReset: SignIn?

  public init() {}

  public func configure(publishableKey: String) async throws {
    // ClerkKit traps on a malformed key, so an unconfigured Worker ("") must never reach it.
    guard publishableKey.hasPrefix("pk_test_") || publishableKey.hasPrefix("pk_live_") else {
      throw ZephyrAuthError.notConfigured
    }
    guard configuredKey != publishableKey else { return try await waitUntilLoaded() }
    if configuredKey == nil {
      Clerk.configure(publishableKey: publishableKey)
    } else {
      _ = try await Clerk.reconfigure(publishableKey: publishableKey)
    }
    configuredKey = publishableKey
    try await waitUntilLoaded()
  }

  public var isSignedIn: Bool { configuredKey != nil && Clerk.shared.session != nil }

  public var profile: AccountProfile? {
    guard configuredKey != nil, let user = Clerk.shared.user else { return nil }
    return Self.profile(of: user)
  }

  public var accountID: String? { configuredKey != nil ? Clerk.shared.user?.id : nil }

  /// The client's active sessions, one per account: Clerk's multi-session mode keeps several, single-session mode one.
  public var accounts: [SignedInAccount] {
    guard configuredKey != nil else { return [] }
    return activeSessions.compactMap { session in
      session.user.map { SignedInAccount(id: $0.id, profile: Self.profile(of: $0)) }
    }
  }

  /// Off unless the Clerk instance turns multi-session handling on (Dashboard, Sessions).
  public var allowsSeveralAccounts: Bool {
    configuredKey != nil && Clerk.shared.environment?.authConfig.singleSessionMode == false
  }

  private var activeSessions: [Session] { Clerk.shared.client?.activeSessions ?? [] }

  private func session(for accountID: String?) -> Session? {
    guard let accountID else { return Clerk.shared.session }
    return activeSessions.first { $0.user?.id == accountID }
  }

  private static func profile(of user: User) -> AccountProfile {
    AccountProfile(firstName: user.firstName, lastName: user.lastName, email: user.primaryEmailAddress?.emailAddress,
                   username: user.username, imageURL: user.hasImage ? URL(string: user.imageUrl) : nil)
  }

  public func signInWithApple(idToken: String?) async throws {
    try requireConfigured()
    try await makeRoomForAnotherAccount()
    if let idToken {
      try await Clerk.shared.auth.signInWithIdToken(idToken, provider: .apple)
    } else {
      // Developer ID Mac apps can't carry the Sign in with Apple entitlement, so the Mac goes through the web.
      try await signInWithOAuth(.apple)
    }
    try await requireSession()
  }

  public func signInWithGoogle() async throws {
    try await signInWithOAuth(.google)
    try await requireSession()
  }

  /// Closing the page is a cancel, not an error to show.
  private func signInWithOAuth(_ provider: OAuthProvider) async throws {
    try requireConfigured()
    try await makeRoomForAnotherAccount()
    do {
      try await Clerk.shared.auth.signInWithOAuth(provider: provider)
    } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
      throw CancellationError()
    }
  }

  /// Sign in when the address has an account, sign up when it doesn't; either way Clerk mails a code.
  public func sendEmailCode(_ email: String) async throws {
    try requireConfigured()
    try await makeRoomForAnotherAccount()
    pendingSignIn = nil
    pendingSignUp = nil
    let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
    do {
      pendingSignIn = try await Clerk.shared.auth.signInWithEmailCode(emailAddress: address)
    } catch {
      let signUp = try await Clerk.shared.auth.signUp(emailAddress: address)
      pendingSignUp = try await signUp.sendEmailCode()
    }
  }

  public func verifyEmailCode(_ code: String) async throws {
    let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
    if let signIn = pendingSignIn {
      _ = try await signIn.verifyCode(trimmed)
    } else if let signUp = pendingSignUp {
      _ = try await signUp.verifyEmailCode(trimmed)
    } else {
      throw ZephyrAuthError.noPendingCode
    }
    pendingSignIn = nil
    pendingSignUp = nil
    try await requireSession()
  }

  public func signIn(username: String, password: String) async throws {
    try requireConfigured()
    try await makeRoomForAnotherAccount()
    try await mappingErrors {
      _ = try await Clerk.shared.auth.signInWithPassword(identifier: Self.trimmed(username), password: password)
    }
    try await requireSession()
  }

  public func signUp(username: String, password: String, email: String?) async throws -> UsernameSignUpStep {
    try requireConfigured()
    try await makeRoomForAnotherAccount()
    pendingSignIn = nil
    pendingSignUp = nil
    let address = email.map(Self.trimmed).flatMap { $0.isEmpty ? nil : $0 }
    return try await mappingErrors {
      let signUp = try await Clerk.shared.auth.signUp(emailAddress: address, password: password, username: Self.trimmed(username))
      if signUp.status == .complete {
        try await requireSession()
        return .signedIn
      }
      if signUp.missingFields.contains(.emailAddress) { throw AccountAuthError.emailRequired }
      guard address != nil, signUp.unverifiedFields.contains(.emailAddress) else { throw ZephyrAuthError.incomplete }
      pendingSignUp = try await signUp.sendEmailCode()
      return .verifyEmail
    }
  }

  /// Clerk resets through a code to the account's email; a username-only account has no way back in by password.
  public func sendPasswordResetCode(username: String) async throws {
    try requireConfigured()
    try await makeRoomForAnotherAccount()
    pendingReset = nil
    try await mappingErrors {
      let signIn = try await Clerk.shared.auth.signIn(Self.trimmed(username))
      guard signIn.supportedFirstFactors?.contains(where: { $0.strategy == .resetPasswordEmailCode }) == true else {
        throw AccountAuthError.noEmailForReset
      }
      pendingReset = try await signIn.sendResetPasswordEmailCode()
    }
  }

  public func resetPassword(code: String, newPassword: String) async throws {
    guard let reset = pendingReset else { throw AccountAuthError.noPendingReset }
    try await mappingErrors {
      let verified = try await reset.verifyCode(Self.trimmed(code))
      _ = try await verified.resetPassword(newPassword: newPassword)
    }
    pendingReset = nil
    try await requireSession()
  }

  /// Clerk's error codes for the failures the sheet words itself; anything else keeps Clerk's own message.
  static func mapped(code: String, message: String?) -> AccountAuthError? {
    switch code {
    case "form_password_incorrect": .wrongPassword
    case "form_identifier_not_found": .noSuchUsername
    case "form_identifier_exists", "form_username_exists": .usernameTaken
    case "too_many_requests", "rate_limit_exceeded", "user_locked": .rateLimited
    case let code where code.hasPrefix("form_password_"): .weakPassword(message)
    default: nil
    }
  }

  private func mappingErrors<T>(_ work: () async throws -> T) async throws -> T {
    do {
      return try await work()
    } catch let error as ClerkAPIError {
      throw Self.mapped(code: error.code, message: error.longMessage ?? error.message) ?? error
    }
  }

  private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  public func switchAccount(to id: String) async throws {
    try requireConfigured()
    guard let session = session(for: id) else { throw ZephyrAuthError.notSignedIn }
    guard session.id != Clerk.shared.session?.id else { return }
    try await Clerk.shared.auth.setActive(sessionId: session.id)
  }

  /// Each account's own session mints its token, so a rider's sync never speaks for whoever is active.
  public func token(for accountID: String?) async throws -> String? {
    guard configuredKey != nil, let session = session(for: accountID) else { return nil }
    return try await session.getToken()
  }

  /// Only that account's session goes; the other riders on this Mac stay signed in.
  public func signOut(accountID: String?) async throws {
    guard configuredKey != nil, let session = session(for: accountID) else { return }
    try await Clerk.shared.auth.signOut(sessionId: session.id)
  }

  /// Single-session mode refuses a sign-in beside a live session, so the active one gives way; it signs in again later.
  private func makeRoomForAnotherAccount() async throws {
    guard !allowsSeveralAccounts, let session = Clerk.shared.session else { return }
    try await Clerk.shared.auth.signOut(sessionId: session.id)
  }

  /// Touching `Clerk.shared` before `Clerk.configure` traps, so every flow checks first.
  private func requireConfigured() throws {
    if configuredKey == nil { throw ZephyrAuthError.notConfigured }
  }

  /// Still not loaded after 10 s is an error, so nobody reads "signed out" off a half-loaded SDK.
  private func waitUntilLoaded() async throws {
    for _ in 0..<100 where !Clerk.shared.isLoaded {
      try await Task.sleep(for: .milliseconds(100))
    }
    guard Clerk.shared.isLoaded else { throw ZephyrAuthError.notLoaded }
  }

  /// A finished flow leaves a session; anything else (a step this app doesn't offer) is an error, not a hang.
  private func requireSession() async throws {
    for _ in 0..<20 where Clerk.shared.session == nil {
      try await Task.sleep(for: .milliseconds(100))
    }
    if Clerk.shared.session == nil { throw ZephyrAuthError.incomplete }
  }
}

public enum ZephyrAuthError: LocalizedError {
  case noPendingCode, incomplete, notLoaded, notConfigured, notSignedIn

  public var errorDescription: String? {
    switch self {
    case .noPendingCode: "Ask for a new code first."
    case .incomplete: "Sign-in needs a step Zephyr doesn't support yet."
    case .notLoaded: "Couldn't reach the sign-in service. Check your connection and try again."
    case .notConfigured: "Sign-in isn't available yet."
    case .notSignedIn: "That rider needs to sign in again."
    }
  }
}
