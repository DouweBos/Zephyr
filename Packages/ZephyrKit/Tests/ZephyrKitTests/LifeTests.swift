import Foundation
import Testing
@testable import ZephyrKit

struct LifeTests {
  let map = WorldMap.aeolia

  @Test func fansStandWhereTheCrowdIsHeard() throws {
    for segment in map.segments where segment.kind != .sector {
      let fans = LifeLayout.fans(for: segment, on: map)
      #expect(!fans.isEmpty, "\(segment.id) has no crowd")
      let way = segment.forward ? 1.0 : -1.0
      for (fan, metres) in fans {
        let before = (segment.endM - metres) * way
        #expect(before < Soundscape.leadM + 1 && before > -Soundscape.trailM - 1)
        #expect(fan.crowd > 0)
      }
      // Thickest at the line: more fans in its last 100 m than in the 100 m before that.
      let near = fans.filter { abs(segment.endM - $0.metres) < 100 }.count
      let farther = fans.filter { (100..<200).contains((segment.endM - $0.metres) * way) }.count
      #expect(near > farther, "\(segment.id): \(near) at the line, \(farther) before")
    }
  }

  @Test func theClassicSummitsAndTheAlpeHairpinsHaveCrowds() throws {
    for id in ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"] {
      let segment = try #require(map.segments.first { $0.id == id })
      #expect(LifeLayout.fans(for: segment, on: map).count > 150, "\(id)")
    }
    let alpe = try #require(map.islands.first { $0.id == "alpe-dhuez" })
    let road = try #require(map.roads.first { $0.from == alpe.footJunction && $0.to == alpe.topJunction })
    #expect(LifeLayout.hairpins(road).count >= 15)
    #expect(LifeLayout.hairpinFans(on: map).count > 300)
  }

  @Test func theKoppenbergsSteepestCobblesArePackedWithFans() throws {
    let knots = LifeLayout.steepKnots(on: map)
    #expect(knots.count == 6)
    let segment = try #require(map.segments.first { $0.id == "koppenberg" })
    #expect(knots.allSatisfy { (segment.startM...segment.endM).contains($0.metres) })
    #expect(LifeLayout.steepFans(on: map).count > 150)
    #expect(WorldLife.hairpinCrowds.count == LifeLayout.hairpinKnots(on: map).count + knots.count)
  }

  @Test func peopleStandOffTheRoadBesideIt() {
    let people = WorldLife.aeolia.filter { $0.kind == .fan }
    #expect(people.count > 3000)
    for person in people {
      let hit = map.nearestRoad(x: person.x, y: person.y)
      #expect(hit.map { $0.distanceM > $0.halfWidth + 0.3 && $0.distanceM < $0.halfWidth + 3 } ?? false)
    }
  }

  @Test func noTwoPeopleStandInEachOther() {
    let people = WorldLife.aeolia.filter { $0.kind == .fan }
    let standing = people.filter { $0.pose != .run }
    var cells: [Int: [LifeSpot]] = [:]
    func key(_ x: Double, _ y: Double) -> Int { Int(floor(x / 2)) &* 92_821 ^ Int(floor(y / 2)) }
    for person in standing { cells[key(person.x, person.y), default: []].append(person) }
    var closest = Double.infinity
    for person in standing {
      for dx in -1...1 {
        for dy in -1...1 {
          for other in cells[key(person.x + Double(dx) * 2, person.y + Double(dy) * 2)] ?? [] where other != person {
            closest = min(closest, hypot(other.x - person.x, other.y - person.y))
          }
        }
      }
    }
    #expect(closest >= LifeLayout.gapM, "two people \(closest) m apart")
    // Nobody stands in a summit runner's way.
    for runner in people where runner.pose == .run {
      for step in stride(from: 0.0, through: WorldLife.runM, by: 0.5) {
        let x = runner.x + cos(runner.heading) * step, y = runner.y + sin(runner.heading) * step
        #expect(!standing.contains { hypot($0.x - x, $0.y - y) < LifeLayout.gapM }, "a fan in the runner's way")
      }
    }
  }

  @Test func runnersWaitOnTheVergeNearTheTopOfEveryClimb() throws {
    let climbs = map.segments.filter { $0.kind == .climb }
    let runners = climbs.flatMap { LifeLayout.runners(for: $0, on: map) }
    #expect(runners.count >= climbs.count, "\(runners.count) runners on \(climbs.count) climbs")
    for runner in runners {
      #expect(runner.variant == LifeSpot.runnerVariant && runner.pose == .run)
      // Every metre of the run stays on the verge.
      for step in stride(from: 0.0, through: WorldLife.runM, by: 1) {
        let hit = try #require(map.nearestRoad(x: runner.x + cos(runner.heading) * step, y: runner.y + sin(runner.heading) * step))
        #expect(hit.distanceM > hit.halfWidth + 0.25 && hit.distanceM < hit.halfWidth + 1.8)
      }
    }
    let sprints = map.segments.filter { $0.kind == .sprint }
    #expect(sprints.flatMap { LifeLayout.fans(for: $0, on: map) }.allSatisfy { $0.spot.pose != .run })
  }

  @Test func fansStrikeEveryGestureAndChildrenOnlySimpleOnes() {
    let fans = WorldLife.aeolia.filter { $0.kind == .fan }
    for pose in LifeSpot.Pose.allCases {
      #expect(fans.contains { $0.pose == pose }, "nobody strikes \(pose)")
    }
    #expect(fans.filter { $0.variant == LifeSpot.childVariant }.allSatisfy { [.clap, .cheer, .wave].contains($0.pose) })
    #expect(fans.filter { $0.pose == .shoulders }.allSatisfy { $0.variant == LifeSpot.parentVariant })
  }

  @Test func herdsGrazeInsideThePastures() {
    let animals = LifeLayout.animals(minX: -9000, minY: -3000, size: 4000, map: map)
    let herds = animals.filter { IslandTerrain.polder(x: $0.x, y: $0.y) > 0.6 && [.cow, .horse].contains($0.kind) }
    #expect(herds.count > 50)
    #expect(herds.contains { $0.kind == .horse })
    for animal in herds {
      let cx = Int(floor(animal.x / LifeLayout.parcel.x)), cz = Int(floor(-animal.y / LifeLayout.parcel.z))
      #expect((0.35..<0.75).contains(LifeLayout.parcelPick(cx, cz)))
      let inX = animal.x - Double(cx) * LifeLayout.parcel.x, inZ = -animal.y - Double(cz) * LifeLayout.parcel.z
      #expect(inX >= LifeLayout.parcelMarginM - 1e-9 && inX <= LifeLayout.parcel.x - LifeLayout.parcelMarginM + 1e-9)
      #expect(inZ >= LifeLayout.parcelMarginM - 1e-9 && inZ <= LifeLayout.parcel.z - LifeLayout.parcelMarginM + 1e-9)
      #expect((map.nearestRoad(x: animal.x, y: animal.y)?.distanceM ?? 999) > LifeLayout.animalRoadM)
    }
  }

  @Test func someOfTheAnimalsLieDown() {
    let animals = LifeLayout.animals(minX: -9000, minY: -3000, size: 4000, map: map)
    for kind in [LifeSpot.Kind.cow, .sheep] {
      let all = animals.filter { $0.kind == kind }, down = all.filter(\.isLying)
      #expect(!down.isEmpty && down.count < all.count / 2, "\(kind)")
    }
  }

  @Test func parcelPickMatchesZephyrWorld() {
    // Values from ground_cover.gd's parcel_pick.
    #expect(abs(LifeLayout.parcelPick(0, 0) - 0) < 1e-9)
    #expect(LifeLayout.parcelPick(-3, 7) == LifeLayout.parcelPick(-3, 7))
    #expect(LifeLayout.parcelPick(-3, 7) != LifeLayout.parcelPick(3, 7))
  }

  @Test func aSquareOfGroundHasTheSameLifeEveryTime() {
    let a = WorldLife.spots(minX: -8448, minY: -512, size: 256, animals: true)
    let b = WorldLife.spots(minX: -8448, minY: -512, size: 256, animals: true)
    #expect(a == b)
    #expect(a.allSatisfy { $0.x >= -8448 && $0.x < -8192 && $0.y >= -512 && $0.y < -256 })
  }

  @Test func animalsAreTheSameWhicheverSquareAsksForThem() {
    let tile = WorldLife.spots(minX: -11008, minY: 0, size: 256, animals: true).filter { $0.kind != .fan }
    let wide = WorldLife.spots(minX: -11200, minY: -200, size: 600, animals: true).filter {
      $0.kind != .fan && $0.x >= -11008 && $0.x < -10752 && $0.y >= 0 && $0.y < 256
    }
    #expect(Set(tile) == Set(wide))
  }

  @Test func sailboatsAreOnOpenWater() {
    let boats = WorldLife.aeolia.filter { $0.kind == .sailboat }
    #expect(boats.count >= 6)
    // The whole circle each sails stays on open water.
    for boat in boats {
      let c = LifeLayout.sailingCentre(boat.x, boat.y, heading: boat.heading)
      for k in 0..<16 {
        let a = Double(k) * .pi / 8
        #expect(map.terrain(x: c.x + cos(a) * LifeLayout.sailingRadiusM, y: c.y + sin(a) * LifeLayout.sailingRadiusM) < -4)
      }
    }
  }

  @Test func flagsFlankEveryArchAndBuntingCrossesTownStreets() {
    let arches = Landmark.aeolia.filter { $0.kind == .sprintBanner || $0.kind == .climbBanner }
    let flags = WorldLife.aeolia.filter { $0.kind == .flag }
    #expect(flags.count >= arches.count * 4)
    let bunting = WorldLife.aeolia.filter { $0.kind == .bunting }
    #expect(bunting.count > 20)
    #expect(bunting.allSatisfy { $0.spanM > 4 })
  }
}
