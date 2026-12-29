import Foundation
import Testing
@testable import ZephyrKit

/// The assistant on the iPhone through the Mac, over the ride companion's link.
struct AssistantRemoteTests {
  func roundTrip(_ message: RideRemoteMessage) throws -> RideRemoteMessage? {
    var deframer = RideRemoteCodec.Deframer()
    return try deframer.push(RideRemoteCodec.frame(message)).first
  }

  @Test func assistantMessagesCrossTheCompanionsLinkWithTheirLinks() throws {
    let chat = UUID()
    let ask = RideRemoteMessage.assistantRequest(.ask(chatID: nil, text: "Why is Thursday easier?",
                                                      mentions: [.session(id: "s-thu")]))
    #expect(try roundTrip(ask) == ask)
    let answer = AssistantRemoteItem(kind: .assistant("Thursday eased after your tired check-in."),
                                     links: [.session(id: "s-thu"), .workout(id: "sweet-spot-3x15"), .screen("plan")])
    let events: [RideRemoteMessage] = [
      .assistantEvent(.state(.available(account: "rider@example.com", model: "sonnet"))),
      .assistantEvent(.chat(id: chat, title: "Why is Thursday easier?")),
      .assistantEvent(.item(chatID: chat, answer)),
      .assistantEvent(.item(chatID: chat, AssistantRemoteItem(kind: .tool(title: "Skip the session", status: .running,
                                                                         waitsForYes: true)))),
      .assistantEvent(.turn(chatID: chat, running: false, followUps: ["Move it to Friday"], issue: nil)),
    ]
    for event in events { #expect(try roundTrip(event) == event) }
  }

  @Test func anOlderPhoneSkipsAssistantMessagesAndKeepsTheRide() throws {
    // A message this build can't read (a newer case) is skipped whole; the status after it still arrives.
    var frames = Data()
    let unknown = try JSONSerialization.data(withJSONObject: ["assistantSomethingNew": ["_0": 1]])
    var length = UInt32(unknown.count).bigEndian
    frames += Data(bytes: &length, count: 4) + unknown
    frames += try RideRemoteCodec.frame(.idle)
    var deframer = RideRemoteCodec.Deframer()
    #expect(try deframer.push(frames) == [.idle])
  }

  @Test func everyItemFitsInOneMessage() throws {
    let long = AssistantRemoteItem(kind: .assistant(String(repeating: "Zone 2 é ", count: 20_000))).fitted()
    guard case .assistant(let text) = long.kind else { Issue.record("kind changed"); return }
    #expect(text.utf8.count <= AssistantRemoteItem.maxTextBytes && text.hasSuffix("…"))
    let framed = try RideRemoteCodec.frame(.assistantEvent(.item(chatID: UUID(), long)))
    #expect(framed.count <= RideRemoteCodec.maxMessageBytes + 4)
  }

  @Test func onlyAPhoneSignedInAsTheMacsRiderReachesTheAssistant() {
    #expect(AssistantRemoteAccess.allows(phone: "sam", rider: "sam"))
    #expect(!AssistantRemoteAccess.allows(phone: "alex", rider: "sam"), "another rider's chats and plan stay theirs")
    #expect(!AssistantRemoteAccess.allows(phone: nil, rider: "sam"), "a phone that says no account gets nothing")
    #expect(!AssistantRemoteAccess.allows(phone: "sam", rider: nil), "a Mac signed out has no assistant")
    #expect(RideRemoteAccess.allowsControl(phone: nil, rider: "sam"), "watching a ride stays as it was")
  }

  @Test func thePhoneKeepsTheOpenChatAsTheMacStreamsIt() {
    var phone = AssistantRemoteTranscript()
    #expect(!phone.canAsk)
    phone.apply(.state(.available(account: "rider@example.com", model: "sonnet")))
    #expect(phone.canAsk)
    let chat = UUID(), other = UUID()
    phone.apply(.chat(id: chat, title: "How's my week?"))
    let answer = AssistantRemoteItem(kind: .assistant("Look"))
    phone.apply(.item(chatID: chat, AssistantRemoteItem(kind: .user("How's my week?"))))
    phone.apply(.turn(chatID: chat, running: true, followUps: [], issue: nil))
    phone.apply(.item(chatID: chat, answer))
    var longer = answer
    longer.kind = .assistant("Looking good: rest Thursday.")
    phone.apply(.item(chatID: chat, longer))
    // Another chat's lines, still streaming on the Mac, stay out of this one.
    phone.apply(.item(chatID: other, AssistantRemoteItem(kind: .assistant("Elsewhere"))))
    #expect(phone.items.count == 2 && phone.items.last == longer && phone.isRunning)
    phone.apply(.turn(chatID: chat, running: false, followUps: ["Move Thursday"], issue: nil))
    #expect(!phone.isRunning && phone.followUps == ["Move Thursday"])
    phone.lostMac()
    #expect(!phone.canAsk && phone.items.count == 2)
    phone.startFresh()
    #expect(phone.chatID == nil && phone.items.isEmpty)
  }
}
