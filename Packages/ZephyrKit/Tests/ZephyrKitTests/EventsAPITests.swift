import Foundation
import Testing
@testable import ZephyrKit

/// Zephyr Ride's calendar comes from its server: the shape of `/api/events` and `/api/world/events`, and signing up.
struct EventsAPITests {
  static let event = """
    {"id":"2027-01-08-0630","kind":"race","name":"Hill Masters","start":"2027-01-08T05:30:00Z","routeID":"beacon-loop",
    "routeName":"Beacon Loop","laps":2,"fieldSize":24,"distanceM":27000,"isSummitFinish":false,
    "penOpens":"2027-01-08T05:20:00Z","closes":"2027-01-08T05:30:00Z"}
    """
  static let ride = """
    {"id":"2027-01-08-0600","kind":"groupRide","name":"Tempo Train","start":"2027-01-08T05:00:00Z","routeID":"outer-dyke",
    "routeName":"Outer Dyke","laps":1,"band":[2.8,3.3],"leaderWattsPerKg":3.1,"fieldSize":15,"distanceM":24640,
    "isSummitFinish":false,"penOpens":"2027-01-08T04:50:00Z","closes":"2027-01-08T05:10:00Z"}
    """

  func api(_ transport: StubTransport, token: String? = "tok") -> ZephyrAPI {
    ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: transport, token: { token })
  }

  @Test func theRidersCalendarCarriesFitsOffersAndSignUps() async throws {
    let stub = StubTransport()
    stub.responses["GET /api/events"] = (200, """
      {"day":"2027-01-08","events":[\(Self.ride),\(Self.event)],"offers":["2027-01-08-0600"],"category":"C",
      "signedUp":["2027-01-08-0630"],"fits":[{"eventID":"2027-01-08-0600","verdict":{"kind":"standsIn","sessionID":"s1"},
      "load":{"minutes":42,"intensityFactor":0.8,"tss":45,"needsRecovery":false,"isHighIntensity":false},"warnings":[]},
      {"eventID":"2027-01-08-0630","verdict":{"kind":"offPlan"},"warnings":[{"kind":"restDay","message":"Rest day."}]}]}
      """)
    let day = try await api(stub).events(day: "2027-01-08", timeZone: TimeZone(identifier: "Europe/Amsterdam")!)
    #expect(stub.requests[0].url?.query == "day=2027-01-08&tz=Europe/Amsterdam")
    #expect(day.events.map(\.id) == ["2027-01-08-0600", "2027-01-08-0630"])
    #expect(day.events[0].band == 2.8...3.3 && day.events[0].leaderWattsPerKg == 3.1)
    #expect(day.events[1].penOpens == ISO8601.parse("2027-01-08T05:20:00Z"))
    #expect(day.events[1].canJoin(at: ISO8601.parse("2027-01-08T05:25:00Z")!))
    #expect(!day.events[1].canJoin(at: ISO8601.parse("2027-01-08T05:31:00Z")!))
    #expect(day.fits?[0].verdict.sessionID == "s1" && day.fits?[1].warnings.first?.kind == .restDay)
    #expect(day.category == .c && day.signedUp == ["2027-01-08-0630"])
  }

  @Test func everyoneSeesTheDaysEventsWithoutSigningIn() async throws {
    let stub = StubTransport()
    stub.responses["GET /api/world/events"] = (200, #"{"day":"2027-01-08","events":[\#(Self.event)]}"#)
    let day = try await api(stub, token: nil).worldEvents(day: "2027-01-08")
    #expect(stub.requests[0].value(forHTTPHeaderField: "Authorization") == nil)
    #expect(day.events.count == 1 && day.fits == nil)
  }

  @Test func signingUpAnswersTheEventTheEngineRuns() async throws {
    let stub = StubTransport()
    stub.responses["POST /api/events/2027-01-08-0630/signup"] = (200, #"{"event":\#(Self.event),"fieldSeed":9503}"#)
    let answer = try await api(stub).signUp(eventID: "2027-01-08-0630")
    #expect(answer.event.routeID == "beacon-loop" && answer.fieldSeed == 9503)
    #expect(stub.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer tok")
  }
}
