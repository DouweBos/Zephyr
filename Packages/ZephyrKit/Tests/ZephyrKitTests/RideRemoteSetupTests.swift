import Foundation
import Testing
@testable import ZephyrKit

/// The companion's setup: the road, workout and partners sent once, rebuilt on the phone where the Mac draws them.
struct RideRemoteSetupTests {
  init() { TestRoutes.install() }

  /// A winding 90 km road: longer than any route on the island, to size the message by.
  private static let longRoad: Route = {
    let samples = stride(from: 0.0, through: 90_000, by: 10).map { t in
      RoadSample(x: t, y: 400 * sin(t / 700), elevationM: 40 + 30 * sin(t / 2_300))
    }
    return Route(id: "long-road", name: "Long road", style: .hills, samples: samples, isLoop: false)
  }()

  @Test func aNinetyKilometreRoadFramesUnderTheLimitAndKeepsItsShape() throws {
    let route = Self.longRoad
    #expect(route.lengthM > 90_000)
    let setup = RideRemoteSetup(route: route, workout: nil, steps: nil, partners: PacePartner.partners(ftp: 250, kg: 72))
    #expect(setup.road.count / 3 <= RideRemoteSetup.maxPoints)
    let frame = try RideRemoteCodec.frame(.setup(setup))
    #expect(frame.count < RideRemoteCodec.maxMessageBytes)
    var deframer = RideRemoteCodec.Deframer()
    let received = try deframer.push(frame)
    #expect(received == [.setup(setup)])
    let course = setup.course()
    #expect(abs(course.route.lengthM - route.lengthM) / route.lengthM < 0.005)
    for metres in stride(from: 0.0, to: route.lengthM, by: 7_300) {
      let mac = route.position(at: metres), phone = course.route.position(at: course.local(metres))
      #expect(hypot(mac.x - phone.x, mac.y - phone.y) < 5, "at \(metres) m")
      #expect(abs(mac.elevationM - phone.elevationM) < 2)
    }
  }

  @Test func aLibraryRouteIsTheLibrarysOwnOnThePhone() throws {
    let route = try #require(TestRoutes.route(id: "polder-loop"))
    let course = RideRemoteSetup(route: route, workout: nil, steps: nil, partners: nil).course()
    #expect(course.route == route)
    #expect(course.scale == 1)
  }

  @Test func aLoopOffTheLibraryIsRebuiltWithinAFewMetres() throws {
    let library = try #require(TestRoutes.route(id: "beech-hills"))
    let samples = library.points.map { RoadSample(x: $0.x, y: $0.y, elevationM: $0.elevationM) } + [RoadSample(
      x: library.points[0].x, y: library.points[0].y, elevationM: library.points[0].elevationM)]
    let route = Route(id: "free-ride", name: "Free ride", style: .hills, samples: samples, isLoop: true)
    let course = RideRemoteSetup(route: route, workout: nil, steps: nil, partners: nil).course()
    #expect(course.route.isLoop)
    #expect(abs(course.route.lengthM - route.lengthM) < 0.01 * route.lengthM)
    for metres in stride(from: 0.0, to: route.lengthM, by: 1_100) {
      let mac = route.position(at: metres), phone = course.route.position(at: course.local(metres))
      #expect(hypot(mac.x - phone.x, mac.y - phone.y) < 5, "at \(metres) m")
    }
  }

  @Test func theWorkoutsIntervalsLandOnThePhonesRoad() throws {
    TestCatalog.load()
    let route = try #require(TestRoutes.route(id: "beech-hills"))
    let template = try #require(WorkoutLibrary.template(id: "vo2-5x4"))
    let steps = template.steps(for: .indoor)
    let workout = RouteWorkout(steps: steps, ftp: 250, physics: RidePhysics(riderKg: 72), route: route, startM: 500)
    let setup = RideRemoteSetup(route: route, workout: workout, steps: steps, partners: nil)
    let course = setup.course()
    #expect(course.placements == workout.placements)
    #expect(setup.steps == steps)
    // A workout, or another road, is a new setup to send; the same ride again is not.
    #expect(setup.key != RideRemoteSetup(route: route, workout: nil, steps: nil, partners: nil).key)
    #expect(setup.key == RideRemoteSetup(route: route, workout: workout, steps: steps, partners: nil).key)
  }

  @Test func helloSetupAndTheCompanionsCommandsCrossTheStream() throws {
    let route = try #require(TestRoutes.route(id: "polder-loop"))
    let messages: [RideRemoteMessage] = [.hello(RideRemoteHello()), .setup(RideRemoteSetup(route: route, workout: nil, steps: nil, partners: nil)),
                                         .command(.startWorkout("vo2-5x4")), .command(.pacePartner(.tempo))]
    var deframer = RideRemoteCodec.Deframer()
    #expect(try deframer.push(messages.map(RideRemoteCodec.frame).reduce(Data(), +)) == messages)
    #expect(RideRemoteHello().version == RideRemoteCodec.version)
  }

  @Test func aMessageFromANewerBuildIsSkippedAndTheStreamCarriesOn() throws {
    let unknown = Data(#"{"wave":{"_0":"Ansel Hart"}}"#.utf8)
    var length = UInt32(unknown.count).bigEndian
    let stream = try RideRemoteCodec.frame(.idle) + Data(bytes: &length, count: 4) + unknown + RideRemoteCodec.frame(.command(.lap))
    var deframer = RideRemoteCodec.Deframer()
    #expect(try deframer.push(stream) == [.idle, .command(.lap)])
  }
}
