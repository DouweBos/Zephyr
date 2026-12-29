import Foundation

/// The signed-in person as the sign-in provider knows them. Never leaves the device.
public struct AccountProfile: Codable, Hashable, Sendable {
  public var firstName: String?
  public var lastName: String?
  public var email: String?
  public var username: String?
  public var imageURL: URL?

  public init(firstName: String? = nil, lastName: String? = nil, email: String? = nil, username: String? = nil,
              imageURL: URL? = nil) {
    self.firstName = firstName
    self.lastName = lastName
    self.email = email
    self.username = username
    self.imageURL = imageURL
  }

  public var displayName: String {
    let name = [firstName, lastName].compactMap { $0 }.joined(separator: " ")
    return name.isEmpty ? (username ?? email ?? "Signed in") : name
  }

  public var initials: String {
    let letters = [firstName, lastName].compactMap { $0?.first }.map(String.init).joined()
    return letters.isEmpty ? String((username ?? email ?? "?").prefix(1)).uppercased() : letters
  }
}

public enum AccountSignInProvider: String, Sendable { case apple, google, email, username }

/// What creating a username account needs next: nothing (signed in), or the emailed code confirming its address.
public enum UsernameSignUpStep: Sendable, Equatable { case signedIn, verifyEmail }

/// The sign-in failures every implementation reports alike, so the app shows one wording whichever is behind it.
public enum AccountAuthError: LocalizedError, Equatable {
  case wrongPassword, noSuchUsername, usernameTaken, rateLimited, emailRequired, noEmailForReset, noPendingReset
  case weakPassword(String?)

  public var errorDescription: String? {
    switch self {
    case .wrongPassword: "That username and password don't match."
    case .noSuchUsername: "No account has that username. Create one instead?"
    case .usernameTaken: "That username is taken. Try another."
    case .rateLimited: "Too many tries. Wait a minute and try again."
    case .emailRequired: "Add an email: accounts need one to sign up."
    case .noEmailForReset:
      "This account has no email, so its password can't be reset here. Sign in another way or create a new account."
    case .noPendingReset: "Ask for a new reset code first."
    case .weakPassword(let reason): reason ?? "Use at least 8 characters."
    }
  }
}

/// One account signed in on this device: its stable id (the sign-in provider's user id) and who it is.
public struct SignedInAccount: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  public var profile: AccountProfile

  public init(id: String, profile: AccountProfile) {
    self.id = id
    self.profile = profile
  }
}

/// Sign-in behind a protocol: ZephyrAuth implements it with Clerk, tests and previews with `MockAccountAuth`.
/// Several accounts can be signed in on one device; one is active, and each keeps its own token.
@MainActor
public protocol AccountAuthenticating: AnyObject {
  func configure(publishableKey: String) async throws
  var isSignedIn: Bool { get }
  var profile: AccountProfile? { get }
  /// The active account, the one a new sign-in or `token()` speaks for.
  var accountID: String? { get }
  /// Every account signed in on this device, the active one among them.
  var accounts: [SignedInAccount] { get }
  /// Whether another account can sign in beside the active one; when not, signing in replaces it.
  var allowsSeveralAccounts: Bool { get }
  /// With the identity token from the system's Sign in with Apple button, or nil to sign in through the web.
  func signInWithApple(idToken: String?) async throws
  func signInWithGoogle() async throws
  func sendEmailCode(_ email: String) async throws
  /// Completes an emailed code: a sign-in, a sign-up by email, or a username sign-up confirming its address.
  func verifyEmailCode(_ code: String) async throws
  func signIn(username: String, password: String) async throws
  /// Email is optional unless the instance requires one; given, it's confirmed with a code (`verifyEmailCode`).
  func signUp(username: String, password: String, email: String?) async throws -> UsernameSignUpStep
  /// Emails a reset code to the account's address; an account without one throws `AccountAuthError.noEmailForReset`.
  func sendPasswordResetCode(username: String) async throws
  func resetPassword(code: String, newPassword: String) async throws
  /// Makes a signed-in account the active one.
  func switchAccount(to id: String) async throws
  /// A short-lived session JWT for `Authorization: Bearer`, for that account (nil: the active one).
  func token(for accountID: String?) async throws -> String?
  /// Signs that account out of this device (nil: the active one); the others stay signed in.
  func signOut(accountID: String?) async throws
}

extension AccountAuthenticating {
  public func token() async throws -> String? { try await token(for: nil) }
  public func signOut() async throws { try await signOut(accountID: nil) }
}
