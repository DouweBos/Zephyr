import Foundation
import Testing
@testable import ZephyrKit

struct RiderRosterTests {
  private let sam = MockAccountAuth.fixtures[0]
  private let alex = MockAccountAuth.fixtures[1]

  @Test func riderOrderStaysAndProfilesRefresh() {
    var roster = RiderRoster()
    roster.add(sam)
    roster.add(alex)
    var renamed = sam
    renamed.profile.firstName = "Samantha"
    roster.add(renamed)
    #expect(roster.riders.map(\.id) == [sam.id, alex.id])
    #expect(roster.rider(sam.id)?.profile.firstName == "Samantha")
  }

  @Test func launchAsksOnlyWithSeveralRidersAndNoneNamed() {
    var roster = RiderRoster()
    roster.add(sam)
    #expect(!roster.asksAtLaunch(requested: nil))
    roster.add(alex)
    #expect(roster.asksAtLaunch(requested: nil))
    #expect(!roster.asksAtLaunch(requested: alex.id))
  }

  @Test func aRiderWhoStartsWithoutAskingOpensUntilTheyLeave() throws {
    var roster = RiderRoster()
    roster.add(sam)
    roster.add(alex)
    roster.activate(alex.id)
    roster.startWithoutAsking(as: sam.id)
    #expect(!roster.asksAtLaunch(requested: nil))
    #expect(roster.launchRider()?.id == sam.id)
    #expect(roster.launchRider(requested: alex.id)?.id == alex.id)
    let decoded = try JSONDecoder().decode(RiderRoster.self, from: JSONEncoder().encode(roster))
    #expect(decoded.startsAs?.id == sam.id)
    roster.startWithoutAsking(as: nil)
    #expect(roster.asksAtLaunch(requested: nil))
    roster.startWithoutAsking(as: sam.id)
    roster.remove(sam.id)
    roster.add(MockAccountAuth.fixtures[2])
    #expect(roster.startsAs == nil && roster.asksAtLaunch(requested: nil))
    roster.startWithoutAsking(as: "nobody")
    #expect(roster.startsAsID == nil)
  }

  @Test func theLastRiderIsTheDefault() {
    var roster = RiderRoster()
    roster.add(sam)
    roster.add(alex)
    roster.activate(alex.id, at: Date(timeIntervalSince1970: 100))
    roster.activate(sam.id, at: Date(timeIntervalSince1970: 50))
    #expect(roster.lastRider?.id == sam.id)
    roster.activate(nil)
    #expect(roster.lastRider?.id == alex.id)
  }

  @Test func removingARiderForgetsThemAndTheirTurn() {
    var roster = RiderRoster()
    roster.add(sam)
    roster.add(alex)
    roster.activate(alex.id)
    roster.remove(alex.id)
    #expect(roster.riders.map(\.id) == [sam.id])
    #expect(roster.activeRiderID == nil)
  }

  @Test func reconcilingKeepsRidersWhoseSessionWent() {
    var roster = RiderRoster()
    roster.add(sam)
    roster.reconcile(with: [alex])
    #expect(roster.riders.map(\.id) == [sam.id, alex.id])
  }

  @Test func storageKeysAreSafeFolderNames() {
    #expect(Rider(id: "user_2abcDEF-9", profile: AccountProfile()).storageKey == "user_2abcDEF-9")
    #expect(Rider(id: "../etc/x y", profile: AccountProfile()).storageKey == "etcxy")
    #expect(Rider(id: "/", profile: AccountProfile()).storageKey == "rider")
  }

  @MainActor @Test func mockAccountsSignInBesideEachOtherWithTheirOwnTokens() async throws {
    let auth = MockAccountAuth(signedIn: true, riders: 2)
    #expect(auth.accounts.map(\.id) == ["mock-sam", "mock-alex"])
    #expect(auth.accountID == "mock-sam")
    try await auth.switchAccount(to: "mock-alex")
    #expect(auth.profile?.firstName == "Alex")
    #expect(try await auth.token(for: "mock-sam") == "mock-token-mock-sam")
    try await auth.signOut()
    #expect(auth.accounts.map(\.id) == ["mock-sam"])
    #expect(!auth.isSignedIn)
    #expect(try await auth.token(for: "mock-alex") == nil)
  }

  @MainActor @Test func withOneAccountAllowedASignInReplacesTheActiveOne() async throws {
    let auth = MockAccountAuth(signedIn: true, allowsSeveralAccounts: false)
    try await auth.sendEmailCode("alex@example.com")
    try await auth.verifyEmailCode("424242")
    #expect(auth.accounts.map(\.id) == ["mock-alex"])
  }

  @Test func onlyAPhoneSignedInAsSomeoneElseIsRefusedControl() throws {
    #expect(RideRemoteAccess.allowsControl(phone: "a", rider: "a"))
    #expect(RideRemoteAccess.allowsControl(phone: nil, rider: "a"))
    #expect(RideRemoteAccess.allowsControl(phone: "a", rider: nil))
    #expect(!RideRemoteAccess.allowsControl(phone: "b", rider: "a"))
    // Older builds read past the added fields.
    let hello = try RideRemoteCodec.frame(.hello(RideRemoteHello(accountID: "a")))
    var deframer = RideRemoteCodec.Deframer()
    #expect(try deframer.push(hello) == [.hello(RideRemoteHello(accountID: "a"))])
    let old = Data(#"{"hello":{"_0":{"version":2}}}"#.utf8)
    #expect(try JSONDecoder().decode(RideRemoteMessage.self, from: old) == .hello(RideRemoteHello()))
  }
}
