import Foundation
import Testing
@testable import ZephyrKit

/// Group rides, pace partners, races and their watch, group-ride fences and sticky bottles, timed over segments: the
/// Rust `group`, `race_watch` and `segments` modules' parity, ride by scripted ride.
struct SimGroupGoldenTests {
  init() { TestCatalog.load() }

  static func route(_ id: String) -> Route { SimRouteGoldenTests.route(id) }

  /// An open road as a free ride grows it: a few roads on from one of the island's.
  static var openRoad: Route {
    var ride = FreeRide(start: Traversal(road: WorldMap.aeolia.roads[5].id, forward: true))
    for _ in 0..<4 { ride.extendIfNeeded(at: ride.route.lengthM) }
    return ride.route
  }

  static func event(_ kind: RideEvent.Kind, _ id: String, laps: Int, field: Int, band: ClosedRange<Double>? = nil,
                    finish: RideEvent.Finish? = nil, workoutID: String? = nil) -> RideEvent {
    RideEvent(id: "golden-\(id)", kind: kind, name: "Golden \(id)", start: Date(timeIntervalSinceReferenceDate: 0), routeID: id,
              laps: laps, band: band, workoutID: workoutID, fieldSize: field, finish: finish)
  }

  static var scenarios: [SimGroupScenario] {
    let workout = WorkoutLibrary.all.first { $0.category == .endurance && (40...75).contains($0.durationMinutes(for: .indoor)) }!
    let open = openRoad
    return [
      SimGroupScenario(name: "free-col", routeID: "col-du-vent", route: route("col-du-vent"), seed: 3, startM: 1200, seconds: 2400,
                       script: [[0, 210], [300, 260], [320, 420], [340, 230], [900, 300], [1500, 180], [2000, 450], [2030, 220]]),
      SimGroupScenario(name: "free-crit", routeID: "harbour-crit", route: route("harbour-crit"), seed: 9, kg: 68, ftp: 300,
                       seconds: 1800, script: [[0, 240], [600, 330], [700, 0], [740, 250]]),
      SimGroupScenario(name: "partner", routeID: "polder-classic", route: route("polder-classic"), seed: 17,
                       partner: PacePartner.partners(ftp: 260, kg: 75).first { $0.pace == .endurance }, seconds: 1500,
                       script: [[0, 190], [400, 90], [600, 230], [1100, 160]], actions: [(900, "partner:tempo")]),
      SimGroupScenario(name: "workout", routeID: "polder-classic", route: route("polder-classic"), seed: 23, startM: 9000,
                       ridesYourWorkout: true, seconds: 1200,
                       script: [[0, 160], [300, 290], [480, 150], [600, 290], [780, 150], [900, 320], [1080, 140]]),
      SimGroupScenario(name: "open-road", routeID: "open-road", route: open, inlineRoute: true, seed: 31, seconds: 1200,
                       script: [[0, 220], [500, 350], [530, 200]], actions: [(700, "rejoin")]),
      SimGroupScenario(name: "race-crit", routeID: "harbour-crit", route: route("harbour-crit"), seed: 41, seconds: 2100, every: 15,
                       event: event(.race, "harbour-crit", laps: 4, field: 30), script: [[0, 280], [900, 340], [1500, 300]],
                       actions: [(5, "rival:3"), (5, "rival:7"), (6, "rival:7"), (8, "rival:12"), (400, "focus:4")]),
      SimGroupScenario(name: "race-summit", routeID: "alpe-dhuez", route: route("alpe-dhuez"), seed: 43, kg: 64, ftp: 290,
                       seconds: 1200, every: 15, event: event(.race, "alpe-dhuez", laps: 1, field: 22, finish: .summit),
                       script: [[0, 300]], actions: [(30, "rival:2")]),
      SimGroupScenario(name: "group-fence", routeID: "polder-classic", route: route("polder-classic"), seed: 47, seconds: 900,
                       event: event(.groupRide, "polder-classic", laps: 1, field: 24, band: 2.0...2.5),
                       script: [[0, 180], [60, 380], [400, 200]]),
      SimGroupScenario(name: "group-bottle", routeID: "harbour-crit", route: route("harbour-crit"), seed: 53, seconds: 1000,
                       event: event(.groupRide, "harbour-crit", laps: 6, field: 18, band: 2.3...2.8),
                       script: [[0, 200], [120, 90], [420, 210]], actions: [(200, "bottle"), (300, "bottle"), (520, "bottle"), (700, "leave")]),
      SimGroupScenario(name: "group-workout", routeID: "harbour-crit", route: route("harbour-crit"), seed: 59, seconds: 900,
                       event: event(.groupWorkout, "harbour-crit", laps: 8, field: 16, workoutID: workout.id),
                       workout: (workout.durationMinutes(for: .indoor), workout.intensityFactor(for: .indoor)),
                       script: [[0, 170], [300, 260], [600, 170]]),
    ]
  }

  @Test func rides() throws {
    try SimGolden.check("group-rides", Self.scenarios.map { Golden.Case($0.name, input: $0.input(), output: $0.run()) })
  }
}
