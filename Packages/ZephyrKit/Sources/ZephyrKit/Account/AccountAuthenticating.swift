import Foundation

/// The signed-in person as the sign-in provider knows them. Never leaves the device.
public struct AccountProfile: Codable, Hashable, Sendable {
  public var firstName: String?
  public var lastName: String?
  public var email: String?
  public var imageURL: URL?

  public init(firstName: String? = nil, lastName: String? = nil, email: String? = nil, imageURL: URL? = nil) {
    self.firstName = firstName
    self.lastName = lastName
    self.email = email
    self.imageURL = imageURL
  }

  public var displayName: String {
    let name = [firstName, lastName].compactMap { $0 }.joined(separator: " ")
    return name.isEmpty ? (email ?? "Signed in") : name
  }

  public var initials: String {
    let letters = [firstName, lastName].compactMap { $0?.first }.map(String.init).joined()
    return letters.isEmpty ? String((email ?? "?").prefix(1)).uppercased() : letters
  }
}

public enum AccountSignInProvider: String, Sendable { case apple, google, email }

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
  func verifyEmailCode(_ code: String) async throws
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

/// Fixture accounts: Sam first, then Alex and Robin for a Mac shared by several riders (`-ZephyrRiders 2`).
@MainActor
public final class MockAccountAuth: AccountAuthenticating {
  public static let fixtures: [SignedInAccount] = [
    SignedInAccount(id: "mock-sam", profile: AccountProfile(firstName: "Sam", lastName: "Rider", email: "sam@example.com")),
    SignedInAccount(id: "mock-alex", profile: AccountProfile(firstName: "Alex", lastName: "Climber", email: "alex@example.com")),
    SignedInAccount(id: "mock-robin", profile: AccountProfile(firstName: "Robin", lastName: "Sprinter", email: "robin@example.com"))
  ]

  public private(set) var accounts: [SignedInAccount]
  public private(set) var accountID: String?
  public var allowsSeveralAccounts: Bool
  private var pendingEmail: String?

  /// Signed in, the first `riders` fixtures are, Sam active.
  public init(signedIn: Bool = false, riders: Int = 1, allowsSeveralAccounts: Bool = true) {
    self.allowsSeveralAccounts = allowsSeveralAccounts
    accounts = signedIn ? Array(Self.fixtures.prefix(max(1, riders))) : []
    accountID = accounts.first?.id
  }

  public var isSignedIn: Bool { accountID != nil }
  public var profile: AccountProfile? { accounts.first { $0.id == accountID }?.profile }

  public func configure(publishableKey: String) async throws {}

  public func signInWithApple(idToken: String?) async throws { signIn(email: "sam@privaterelay.appleid.com") }
  public func signInWithGoogle() async throws { signIn(email: "sam@example.com") }

  public func sendEmailCode(_ email: String) async throws { pendingEmail = email }

  public func verifyEmailCode(_ code: String) async throws {
    guard let pendingEmail else { throw MockAuthError.noPendingCode }
    guard code == "424242" else { throw MockAuthError.wrongCode }
    signIn(email: pendingEmail)
  }

  public func switchAccount(to id: String) async throws {
    guard accounts.contains(where: { $0.id == id }) else { throw MockAuthError.notSignedIn }
    accountID = id
  }

  public func token(for accountID: String?) async throws -> String? {
    guard let id = accountID ?? self.accountID, accounts.contains(where: { $0.id == id }) else { return nil }
    return "mock-token-\(id)"
  }

  public func signOut(accountID: String?) async throws {
    guard let id = accountID ?? self.accountID else { return }
    accounts.removeAll { $0.id == id }
    if self.accountID == id { self.accountID = nil }
  }

  /// A fixture's address signs in as that fixture; any other is a new rider named Sam Rider, as before.
  private func signIn(email: String) {
    let account = Self.fixtures.first { $0.profile.email == email }
      ?? SignedInAccount(id: "mock-" + email.lowercased(), profile: AccountProfile(firstName: "Sam", lastName: "Rider", email: email))
    if !allowsSeveralAccounts { accounts = [] }
    accounts.removeAll { $0.id == account.id }
    accounts.append(account)
    accountID = account.id
  }

  public enum MockAuthError: LocalizedError {
    case noPendingCode, wrongCode, notSignedIn
    public var errorDescription: String? {
      switch self {
      case .noPendingCode: "Ask for a new code first."
      case .wrongCode: "That code isn't right. (The mock code is 424242.)"
      case .notSignedIn: "That rider isn't signed in on this Mac."
      }
    }
  }
}
