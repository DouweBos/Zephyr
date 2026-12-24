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

/// Sign-in behind a protocol: ZephyrAuth implements it with Clerk, tests and previews with `MockAccountAuth`.
@MainActor
public protocol AccountAuthenticating: AnyObject {
  func configure(publishableKey: String) async throws
  var isSignedIn: Bool { get }
  var profile: AccountProfile? { get }
  /// With the identity token from the system's Sign in with Apple button, or nil to sign in through the web.
  func signInWithApple(idToken: String?) async throws
  func signInWithGoogle() async throws
  func sendEmailCode(_ email: String) async throws
  func verifyEmailCode(_ code: String) async throws
  /// A short-lived session JWT for `Authorization: Bearer`.
  func token() async throws -> String?
  func signOut() async throws
}

@MainActor
public final class MockAccountAuth: AccountAuthenticating {
  public private(set) var isSignedIn: Bool
  public private(set) var profile: AccountProfile?
  private var pendingEmail: String?

  public init(signedIn: Bool = false) {
    isSignedIn = signedIn
    profile = signedIn ? AccountProfile(firstName: "Sam", lastName: "Rider", email: "sam@example.com") : nil
  }

  public func configure(publishableKey: String) async throws {}

  public func signInWithApple(idToken: String?) async throws { signIn(email: "sam@privaterelay.appleid.com") }
  public func signInWithGoogle() async throws { signIn(email: "sam@example.com") }

  public func sendEmailCode(_ email: String) async throws { pendingEmail = email }

  public func verifyEmailCode(_ code: String) async throws {
    guard let pendingEmail else { throw MockAuthError.noPendingCode }
    guard code == "424242" else { throw MockAuthError.wrongCode }
    signIn(email: pendingEmail)
  }

  public func token() async throws -> String? { isSignedIn ? "mock-token" : nil }

  public func signOut() async throws {
    isSignedIn = false
    profile = nil
  }

  private func signIn(email: String) {
    isSignedIn = true
    profile = AccountProfile(firstName: "Sam", lastName: "Rider", email: email)
  }

  public enum MockAuthError: LocalizedError {
    case noPendingCode, wrongCode
    public var errorDescription: String? {
      self == .noPendingCode ? "Ask for a new code first." : "That code isn't right. (The mock code is 424242.)"
    }
  }
}
