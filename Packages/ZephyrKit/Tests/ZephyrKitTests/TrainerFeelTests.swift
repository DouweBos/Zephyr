import Foundation
import Testing
@testable import ZephyrKit

struct TrainerFeelTests {
  init() { TestCatalog.load() }

  @Test func difficultyScalesClimbsFromNoneToTheFullGrade() {
    #expect(TrainerFeel(difficulty: 0).feltGrade(0.08) == 0)
    #expect(TrainerFeel(difficulty: 0.25).feltGrade(0.08) == 0.02)
    #expect(TrainerFeel.standard.feltGrade(0.08) == 0.04, "Zwift's default: half")
    #expect(TrainerFeel(difficulty: 1).feltGrade(0.08) == 0.08)
    #expect(TrainerFeel(difficulty: 3).feltGrade(0.08) == 0.08, "clamped to 100%")
  }

  @Test func descentFeelSharesTheDescentDownToTheFloor() {
    #expect(abs(TrainerFeel.standard.feltGrade(-0.04) - -0.01) < 1e-9, "half again of half")
    #expect(TrainerFeel(descentShare: 0).feltGrade(-0.04) == 0, "descents felt flat")
    #expect(abs(TrainerFeel(difficulty: 1, descentShare: 1).feltGrade(-0.015) - -0.015) < 1e-9, "as steep as the road")
    #expect(TrainerFeel(difficulty: 1, descentShare: 1).feltGrade(-0.12) == TrainerFeel.descentFloor, "never past the floor")
  }

  @Test func steadyClimbSmoothsTheClimbsSpikes() throws {
    for id in ["koppenberg", "alpe-dhuez"] {
      let route = try #require(RouteLibrary.route(id: id))
      let climb = try #require(route.climbs.max { $0.endM - $0.startM < $1.endM - $1.startM })
      var plain: [Double] = [], steady: [Double] = []
      for d in stride(from: climb.startM, to: climb.endM, by: 10) {
        plain.append(TrainerFeel.standard.roadGrade(on: route, at: d))
        steady.append(TrainerFeel(steadyClimb: true).roadGrade(on: route, at: d))
      }
      func jumps(_ grades: [Double]) -> Double { zip(grades, grades.dropFirst()).map { abs($1 - $0) }.reduce(0, +) }
      #expect(jumps(steady) < jumps(plain) * 0.7, "\(id): the resistance moves a third less, \(jumps(steady)) vs \(jumps(plain))")
      #expect(steady.max()! < plain.max()!, "\(id): the steepest spike is cut")
      let mean = { (grades: [Double]) in grades.reduce(0, +) / Double(grades.count) }
      #expect(abs(mean(steady) - mean(plain)) < 0.005, "\(id): the climb as a whole is as steep")
    }
  }

  @Test func theNeutralGearIsPlainSimAtAnyCadence() {
    for cadence in [0.0, 60, 90, 120] {
      for felt in [-0.02, 0, 0.04, 0.1] {
        let grade = VirtualGears.trainerGrade(felt: felt, gear: VirtualGears.neutral, cadence: cadence, crr: 0.004, draft: 0.2,
                                              massKg: 80)
        #expect(abs(grade - felt) < 1e-9)
      }
    }
  }

  @Test func aVirtualGearAsksThePowerItWouldOnTheRoad() {
    let mass = 80.0, crr = 0.004, felt = 0.03, cadence = 90.0
    let air = RidePhysics(riderKg: 0)
    let cw = 0.5 * air.airDensity * air.cda
    let neutral = VirtualGears.ratios[VirtualGears.neutral - 1]
    let wheel = cadence / 60 * neutral * VirtualGears.wheelCircumferenceM
    var last = -Double.infinity
    for gear in 1...VirtualGears.count {
      let grade = VirtualGears.trainerGrade(felt: felt, gear: gear, cadence: cadence, crr: crr, draft: 0, massKg: mass)
      #expect(grade > last, "each gear harder than the last")
      last = grade
      guard grade < VirtualGears.maxGrade, grade > TrainerFeel.descentFloor else { continue }
      let road = wheel * VirtualGears.ratios[gear - 1] / neutral
      let roadWatts = (mass * RidePhysics.gravity * (crr + felt) + cw * road * road) * road
      let trainerWatts = (mass * RidePhysics.gravity * (crr + grade) + cw * wheel * wheel) * wheel
      #expect(abs(trainerWatts - roadWatts) < 0.5, "gear \(gear): \(trainerWatts) W vs \(roadWatts) W")
    }
    #expect(VirtualGears.trainerGrade(felt: 0.1, gear: 24, cadence: 110, crr: crr, draft: 0, massKg: mass) == VirtualGears.maxGrade)
    #expect(VirtualGears.trainerGrade(felt: -0.02, gear: 1, cadence: 120, crr: crr, draft: 0, massKg: mass) == TrainerFeel.descentFloor)
  }

  @Test func gearsShiftOneAtATimeWithinTheirRange() {
    var gears = VirtualGears()
    #expect(gears.gear == 12 && gears.ratio == 2.40)
    gears.shift(by: 1)
    #expect(gears.gear == 13)
    gears.shift(by: 30)
    #expect(gears.gear == 24)
    gears.shift(by: -40)
    #expect(gears.gear == 1 && gears.ratio == 0.75)
  }

  @Test func ergNeverHearsAnyFeelSettingOrGear() throws {
    var player = WorkoutPlayer(template: try #require(WorkoutLibrary.template(id: "vo2-5x4")), ftp: 300)
    player.skipInterval()
    let target = try #require(player.ergWatts)
    var director = TrainerDirector()
    var sent: [TrainerCommand] = []
    let feels = [0.0, 0.5, 1].flatMap { difficulty in
      [0.0, 1].flatMap { share in
        [false, true].flatMap { steady in
          [false, true].map { TrainerFeel(difficulty: difficulty, descentShare: share, steadyClimb: steady, virtualShifting: $0) }
        }
      }
    }
    for feel in feels {
      for gear in [1, 12, 24] {
        for grade in [-0.08, 0, 0.12] {
          let road = TrainerDirector.Road(grade: grade, crr: RoadSurface.cobbles.crr, draft: 0.4, feel: feel, gear: gear, cadence: 95)
          let control = TrainerDirector.control(player: player, road: road)
          #expect(control == .erg(target))
          sent += director.commands(for: control)
        }
      }
    }
    #expect(sent == [.targetPower(target)], "the target once; never a grade, Crr or draft")
  }

  @Test func offErgTheFeelShapesOnlyTheGrade() {
    let feel = TrainerFeel(difficulty: 1, virtualShifting: true)
    let road = TrainerDirector.Road(grade: 0.05, crr: RoadSurface.gravel.crr, draft: 0.33, feel: feel, gear: 18, cadence: 85)
    guard case .road(let grade, let crr, let draft) = TrainerDirector.control(player: nil, road: road) else {
      Issue.record("expected the road")
      return
    }
    #expect(grade > 0.05, "a harder gear than neutral feels steeper")
    #expect(crr == RoadSurface.gravel.crr)
    #expect(draft == 0.35)
    var plain = road
    plain.feel.virtualShifting = false
    #expect(TrainerDirector.control(player: nil, road: plain) == .road(grade: 0.05, crr: RoadSurface.gravel.crr, draft: 0.35))
  }

  @Test func aHighGearHoldsItsGradeThroughCadenceWobble() {
    let feel = TrainerFeel(virtualShifting: true)
    // 88 rpm ± 3, as a steady rider's power meter reads it second to second.
    let wobble: [Double] = [88, 91, 85, 89, 86, 90, 91, 85, 87, 88, 85, 91, 89, 86, 90, 85, 88, 91, 86, 89]
    func resends(averaged: Bool) -> (sent: Int, spread: Double) {
      var director = TrainerDirector(), average = CadenceAverage(), sent = 0, grades: [Double] = []
      for cadence in wobble + wobble + wobble {
        average.add(cadence)
        let road = TrainerDirector.Road(grade: 0.01, crr: 0.004, draft: 0, feel: feel, gear: 22,
                                        cadence: averaged ? average.value : cadence)
        let control = TrainerDirector.control(player: nil, road: road)
        if case .road(let grade, _, _) = control { grades.append(grade) }
        sent += director.commands(for: control).filter { if case .simulation = $0 { true } else { false } }.count
      }
      return (sent, grades.dropFirst(CadenceAverage.windowS).max()! - grades.dropFirst(CadenceAverage.windowS).min()!)
    }
    let raw = resends(averaged: false), smoothed = resends(averaged: true)
    #expect(raw.sent > wobble.count * 2, "unsmoothed, the grade goes out most seconds: \(raw.sent)")
    #expect(smoothed.sent * 2 < raw.sent, "averaged, under half as often: \(smoothed.sent) vs \(raw.sent)")
    #expect(smoothed.spread < raw.spread / 2, "and swings under half as far: \(smoothed.spread) vs \(raw.spread)")
  }

  @Test func theCadenceAverageCoversThreeSecondsAndForgetsALostSensor() {
    var average = CadenceAverage()
    #expect(average.value == nil)
    for cadence in [60.0, 90, 90, 90] { average.add(cadence) }
    #expect(average.value == 90, "the last 3 s only")
    average.add(nil)
    #expect(average.value == nil)
  }
}
