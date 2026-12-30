import Foundation

/// Fixture accounts: Sam first, then Alex and Robin for a Mac shared by several riders (`-ZephyrRiders 2`).
/// Each fixture also signs in with its username and `fixturePassword`; `kit` is a username account with no email.
@MainActor
public final class MockAccountAuth: AccountAuthenticating {
  public static let fixtures: [SignedInAccount] = [
    SignedInAccount(id: "mock-sam", profile: AccountProfile(firstName: "Sam", lastName: "Rider", email: "sam@example.com",
                                                            username: "sam")),
    SignedInAccount(id: "mock-alex", profile: AccountProfile(firstName: "Alex", lastName: "Climber", email: "alex@example.com",
                                                             username: "alex")),
    SignedInAccount(id: "mock-robin", profile: AccountProfile(firstName: "Robin", lastName: "Sprinter",
                                                              email: "robin@example.com", username: "robin"))
  ]
  public static let usernameOnly = SignedInAccount(id: "mock-kit", profile: AccountProfile(username: "kit"))
  public static let fixturePassword = "zephyr-rides"
  public static let emailCode = "424242"
  /// Wrong passwords in a row before the mock answers as Clerk's rate limit would.
  public static let attemptsBeforeRateLimit = 5

  public private(set) var accounts: [SignedInAccount]
  public private(set) var accountID: String?
  public var allowsSeveralAccounts: Bool
  private var pendingEmail: String?
  /// A username sign-up waiting on the code confirming its email.
  private var pendingSignUp: (account: SignedInAccount, password: String)?
  private var pendingReset: SignedInAccount?
  private var wrongPasswords = 0
  /// Username accounts by lowercased username, with their passwords; sign-ups add to it.
  private var passwordAccounts: [String: (account: SignedInAccount, password: String)]

  /// Signed in, the first `riders` fixtures are, Sam active.
  public init(signedIn: Bool = false, riders: Int = 1, allowsSeveralAccounts: Bool = true) {
    self.allowsSeveralAccounts = allowsSeveralAccounts
    accounts = signedIn ? Array(Self.fixtures.prefix(max(1, riders))) : []
    accountID = accounts.first?.id
    passwordAccounts = Dictionary(uniqueKeysWithValues: (Self.fixtures + [Self.usernameOnly]).map {
      ($0.profile.username ?? $0.id, ($0, Self.fixturePassword))
    })
  }

  public var isSignedIn: Bool { accountID != nil }
  public var profile: AccountProfile? { accounts.first { $0.id == accountID }?.profile }

  public func configure(publishableKey: String) async throws {}

  public func signInWithApple(idToken: String?) async throws { signIn(email: "sam@privaterelay.appleid.com") }
  public func signInWithGoogle() async throws { signIn(email: "sam@example.com") }

  public func sendEmailCode(_ email: String) async throws {
    pendingSignUp = nil
    pendingEmail = email
  }

  public func verifyEmailCode(_ code: String) async throws {
    guard pendingEmail != nil || pendingSignUp != nil else { throw MockAuthError.noPendingCode }
    guard code == Self.emailCode else { throw MockAuthError.wrongCode }
    if let signUp = pendingSignUp {
      passwordAccounts[signUp.account.profile.username ?? signUp.account.id] = signUp
      add(signUp.account)
      pendingSignUp = nil
    } else if let pendingEmail {
      signIn(email: pendingEmail)
    }
    pendingEmail = nil
  }

  public func signIn(username: String, password: String) async throws {
    guard wrongPasswords < Self.attemptsBeforeRateLimit else { throw AccountAuthError.rateLimited }
    guard let entry = passwordAccounts[Self.key(username)] else { throw AccountAuthError.noSuchUsername }
    guard entry.password == password else {
      wrongPasswords += 1
      throw AccountAuthError.wrongPassword
    }
    wrongPasswords = 0
    add(entry.account)
  }

  public func signUp(username: String, password: String, email: String?) async throws -> UsernameSignUpStep {
    let key = Self.key(username)
    guard passwordAccounts[key] == nil, pendingSignUp?.account.profile.username != key else {
      throw AccountAuthError.usernameTaken
    }
    guard password.count >= 8 else { throw AccountAuthError.weakPassword(nil) }
    let trimmed = email?.trimmingCharacters(in: .whitespaces) ?? ""
    let email = trimmed.isEmpty ? nil : trimmed
    let account = SignedInAccount(id: "mock-user-" + key, profile: AccountProfile(email: email, username: key))
    if email != nil {
      pendingEmail = nil
      pendingSignUp = (account, password)
      return .verifyEmail
    }
    passwordAccounts[key] = (account, password)
    add(account)
    return .signedIn
  }

  public func sendPasswordResetCode(username: String) async throws {
    guard let entry = passwordAccounts[Self.key(username)] else { throw AccountAuthError.noSuchUsername }
    guard entry.account.profile.email != nil else { throw AccountAuthError.noEmailForReset }
    pendingReset = entry.account
  }

  public func resetPassword(code: String, newPassword: String) async throws {
    guard let account = pendingReset else { throw AccountAuthError.noPendingReset }
    guard code == Self.emailCode else { throw MockAuthError.wrongCode }
    guard newPassword.count >= 8 else { throw AccountAuthError.weakPassword(nil) }
    let key = account.profile.username ?? account.id
    passwordAccounts[key] = (account, newPassword)
    pendingReset = nil
    wrongPasswords = 0
    add(account)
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
    add(account)
  }

  private func add(_ account: SignedInAccount) {
    if !allowsSeveralAccounts { accounts = [] }
    accounts.removeAll { $0.id == account.id }
    accounts.append(account)
    accountID = account.id
  }

  private static func key(_ username: String) -> String {
    username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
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
