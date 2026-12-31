import Foundation
import Testing
@testable import ZephyrKit

struct TurnChoiceTests {
  static let fork = TurnChoice(junction: "Polder Cross", toJunctionM: 600, chosen: 1, branches: [
    .init(turn: .left, angle: 1.4, road: "Polder Lane", towards: "Windmill Corner", shape: [[0, 0], [-80, 20]]),
    .init(turn: .straight, angle: 0.1, road: "Dyke Road", towards: "Sluice Gate", shape: [[0, 0], [5, 90]]),
    .init(turn: .right, angle: -1.2, road: "Sluice Road", segment: .init(name: "Sluice Sprint", kind: .sprint), shape: [[0, 0], [80, 10]]),
  ])

  @Test func readsTheEnginesCards() throws {
    let json = """
      {"junction":"Polder Cross","toJunctionM":512.5,"locked":false,"chosen":0,"branches":[
       {"turn":"left","angle":0.9,"road":"Polder Lane","towards":"Windmill Corner","segment":null,"shape":[[0,0],[-4.7,8.8]]},
       {"turn":"right","angle":-1.1,"road":"Sluice Road","towards":null,"segment":{"name":"Sluice Climb","kind":"climb"},"shape":[[0,0]]}]}
      """
    let choice = try #require(TurnChoice(engineJSON: Data(json.utf8)))
    #expect(choice.junction == "Polder Cross" && choice.branches.count == 2 && choice.chosenBranch?.road == "Polder Lane")
    #expect(choice.branches[1].segment == .init(name: "Sluice Climb", kind: .climb))
    #expect(TurnChoice(engineJSON: Data("null".utf8)) == nil)
  }

  @Test func cardsShowOnlyNearAFork() {
    var choice = Self.fork
    #expect(choice.shows)
    choice.toJunctionM = TurnChoice.leadM + 1
    #expect(!choice.shows)
    choice.toJunctionM = 0
    #expect(!choice.shows, "past the junction they go")
    choice.toJunctionM = 300
    choice.branches = [choice.branches[1]]
    #expect(!choice.shows, "one way on is no choice")
  }

  @Test func theArrowsStepAcrossTheCardsUntilTheWayIsLaid() {
    var choice = Self.fork
    #expect(choice.step(left: true) == .left && choice.step(left: false) == .right)
    choice.chosen = 0
    #expect(choice.step(left: true) == nil, "already the leftmost")
    choice.locked = true
    #expect(choice.step(left: false) == nil)
  }

  @Test func eachCardSaysWhereItLeads() {
    let (left, straight, right) = (Self.fork.branches[0], Self.fork.branches[1], Self.fork.branches[2])
    #expect(left.symbol == "arrow.turn.up.left" && straight.symbol == "arrow.up" && right.symbol == "arrow.turn.up.right")
    #expect(left.subtitle == "to Windmill Corner" && right.subtitle == "Sluice Sprint")
    let unnamed = TurnChoice.Branch(turn: .straight, angle: 0.6, road: "", towards: "Col de Vent")
    #expect(unnamed.title == "Col de Vent" && unnamed.subtitle == nil && unnamed.symbol == "arrow.up.left")
  }

  @Test func theCardsReachThePhone() throws {
    var status = RideRemoteStatus(title: "Free ride", phase: .riding)
    status.junction = .init(name: "Polder Cross", metres: 600, turn: .straight, cards: Self.fork)
    let data = try JSONEncoder().encode(status)
    #expect(try JSONDecoder().decode(RideRemoteStatus.self, from: data).junction?.cards == Self.fork)
  }
}
