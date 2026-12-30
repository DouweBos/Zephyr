import Foundation
@testable import ZephyrKit

/// The app's `ZephyrRideSession` loop rebuilt from ZephyrKit's pieces (it lives in the app, out of the package's reach):
/// tick at 20 Hz, the second's recording, workout, event laps and trainer push, the controls and the finish. The Rust
/// `sim::ride::RideSession` is its port; crates/sim/tests/ride.rs drives the same script.
final class SimRide {
  struct Part { let template: WorkoutTemplate; let sessionID: String?; let startSec: Int; var endSec: Int? }

  let route: Route
  let ftp: Double, kg: Double
  let profile: AthleteProfile
  var phase = 0 // 0 ready, 1 riding, 2 finished
  var isPaused = false
  var distance: Double, speed = 0.0, climbed = 0.0
  var group: GroupRide
  var draft = 0.0
  let partnerIsSessionTarget: Bool
  var player: WorkoutPlayer?
  var part: Part?
  var recorder = RideRecorder()
  var displayPower: Int?
  var tracker = ComplianceTracker()
  var segments = SegmentTimer()
  var feel: TrainerFeel
  var gears = VirtualGears()
  var gearCadence = CadenceAverage()
  var gearChanges: [GearChange] = []
  let physics: RidePhysics
  let startDistance: Double
  var lastSecond = 0.0
  var director = TrainerDirector()
  var handover: TrainerHandover?
  var lapMarks: [Int] = []
  var recent: [Double] = []
  var draftSum = 0.0, draftTicks = 0
  let event: RideEvent?
  let eventSessionID: String?
  var eventLapsMarked = 0
  var eventFinishedSec: Int?
  var eventLeftSec: Int?
  var power: Double?, cadence: Double?, heartRate: Double?
  var commands: [TrainerCommand] = []

  init(route: Route, startM: Double, ftp: Double, profile: AthleteProfile, day: Date, template: WorkoutTemplate?,
       sessionID: String?, partner: PacePartner?, event: RideEvent?, eventSessionID: String?,
       feel: TrainerFeel) {
    self.route = route
    self.ftp = ftp
    self.profile = profile
    kg = profile.weightKg
    self.feel = feel
    physics = RidePhysics(riderKg: profile.weightKg)
    startDistance = startM
    distance = startM
    self.event = event
    self.eventSessionID = eventSessionID
    partnerIsSessionTarget = partner?.isWorkoutTarget == true
    let kg = profile.weightKg
    group = event.map { GroupRide(event: $0, route: route, yourKg: kg, yourFTP: ftp, at: startM, seed: Self.seed(for: $0.id, on: day)) }
      ?? GroupRide(seed: Self.seed(for: route.id, on: day), yourKg: kg, yourFTP: ftp, at: startM, isLoop: route.isLoop, partner: partner)
    group.ridesYourWorkout = template != nil && partner == nil
    part = template.map { Part(template: $0, sessionID: sessionID, startSec: 0) }
    player = template.map { WorkoutPlayer(template: $0, ftp: ftp, variant: .indoor) }
    if partner != nil { player?.toggleErg() }
  }

  static func seed(for id: String, on day: Date) -> UInt64 {
    let days = Int(day.timeIntervalSinceReferenceDate / 86400)
    return "\(id)|\(days)".utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
  }

  var ridden: Double { distance - startDistance }
  var surface: RoadSurface { route.stretch(at: distance)?.surface ?? .asphalt }
  var isErg: Bool { player.map { !$0.isErgPaused && !$0.isPaused } ?? false }
  var ridesTheRoad: Bool { phase != 2 && !isPaused && player?.ergWatts == nil }
  var canShift: Bool { feel.virtualShifting && ridesTheRoad }
  var isRidingWorkout: Bool { player.map { !$0.isFinished } ?? false }

  func start(now: Double, at date: Date) {
    guard phase == 0 else { return }
    recorder = RideRecorder(startDate: date)
    phase = 1
    lastSecond = now
    pushTrainer()
  }

  func tick(dt: Double, now: Double) {
    guard phase == 1, !isPaused else { return }
    let before = route.elevation(at: distance), power = power ?? 0
    var physics = physics
    physics.roll(on: surface)
    group.step(route: route, distance: distance, speed: speed, power: power, dt: dt)
    speed = group.towed(physics.advance(speed: speed, power: power, grade: route.smoothedGrade(at: distance), draft: group.you.draft, dt: dt))
    draftSum += group.you.draft
    draftTicks += 1
    distance += speed * dt
    let riders = group.riders.filter(\.isOnRoad).map { rider in
      SegmentTimer.Rider(id: rider.id, name: rider.name, distance: rider.isYou ? distance : rider.distance,
                         power: rider.isYou ? power : rider.power)
    }
    segments.step(route: route, riders: riders, dt: dt, erg: isErg)
    climbed += max(0, route.elevation(at: distance) - before)
    guard now - lastSecond >= 0.999 else { return }
    lastSecond = now
    second()
  }

  func second() {
    recorder.record(power: power, heartRate: heartRate, cadence: cadence, source: SimRideScenario.trainer,
                    devices: [RideDevice(SimRideScenario.trainer)])
    recorder.record(distanceM: ridden, altitudeM: route.elevation(at: distance))
    if canShift, gears.gear != gearChanges.last?.gear {
      gearChanges.append(GearChange(second: max(0, recorder.seconds - 1), gear: gears.gear))
    }
    recent = (recent + [power ?? 0]).suffix(3)
    displayPower = Int((recent.reduce(0, +) / Double(recent.count)).rounded())
    draft = draftTicks > 0 ? draftSum / Double(draftTicks) : group.you.draft
    draftSum = 0
    draftTicks = 0
    refreshEvent()
    if var player, !player.isFinished {
      tracker.record(power: power, interval: player.current, target: player.askedWatts)
      player.observe(power: power, cadence: cadence)
      player.advance()
      if player.isFinished { part?.endSec = recorder.seconds }
      self.player = player
    }
    handover?.step()
    if handover?.isDone == true { handover = nil }
    gearCadence.add(cadence)
    pushTrainer()
  }

  func refreshEvent() {
    guard let run = group.run else { return }
    let lapM = route.lengthM
    let marks = [run.rollOutM] + (lapM > 0 ? stride(from: run.startM + lapM, to: run.finishM, by: lapM).map { $0 } : []) + [run.finishM]
    let passed = marks.filter { distance >= $0 }.count
    if run.isRace, passed > eventLapsMarked {
      eventLapsMarked = passed
      markLap()
    }
    if eventLeftSec == nil, group.leftEventAt != nil {
      eventLeftSec = recorder.seconds
      markLap()
    }
    if eventFinishedSec == nil, run.finishTimes[0] != nil {
      eventFinishedSec = recorder.seconds
      if !run.isRace { markLap() }
    }
  }

  func pushTrainer() {
    let road = TrainerDirector.Road(grade: feel.roadGrade(on: route, at: distance), crr: surface.crr, draft: draft, feel: feel,
                                    gear: gears.gear, cadence: gearCadence.value ?? cadence, massKg: physics.massKg)
    let wanted = TrainerDirector.control(player: player, road: road, paused: isPaused)
    let control = handover?.shape(wanted) ?? wanted
    commands += director.commands(for: control, feel: isPaused ? .off : feel.roadFeel(on: surface, speed: speed))
  }

  func startWorkout(_ template: WorkoutTemplate) {
    guard phase != 2, !isRidingWorkout else { return }
    let at = recorder.seconds
    if phase == 1, at > 0 { lapMarks.append(at) }
    handOver()
    part = Part(template: template, sessionID: nil, startSec: at)
    player = WorkoutPlayer(template: template, ftp: ftp, variant: .indoor)
    tracker = ComplianceTracker()
    group.ridesYourWorkout = group.pacePartner == nil
    pushTrainer()
  }

  func dropWorkout() {
    guard isRidingWorkout else { return }
    let at = recorder.seconds
    if at > 0 { lapMarks.append(at) }
    handOver()
    part?.endSec = at
    player = nil
    group.ridesYourWorkout = false
    pushTrainer()
  }

  func markLap() {
    guard phase == 1, recorder.seconds > 0, lapMarks.last != recorder.seconds else { return }
    lapMarks.append(recorder.seconds)
  }

  func togglePause() {
    guard phase == 1 else { return }
    isPaused.toggle()
    player?.togglePause()
    if isPaused { speed = 0 }
    pushTrainer()
  }

  func handOver() {
    guard phase == 1 else { return }
    handover = TrainerHandover(fromWatts: Double(displayPower ?? Int(power ?? 0)))
  }

  func shift(up: Bool) {
    guard canShift else { return }
    let before = gears.gear
    gears.shift(by: up ? 1 : -1)
    guard gears.gear != before else { return }
    pushTrainer()
  }

  func act(_ action: String, later: WorkoutTemplate?) {
    let parts = action.split(separator: ":").map(String.init)
    switch parts[0] {
    case "workout": if let later { startWorkout(later) }
    case "drop": dropWorkout()
    case "lap": markLap()
    case "pause": togglePause()
    case "erg": handOver(); player?.toggleErg(); pushTrainer()
    case "up", "down": player?.adjustIntensity(by: parts[0] == "up" ? 0.05 : -0.05); pushTrainer()
    case "skip": player?.skipInterval(); pushTrainer()
    case "extend": player?.extendInterval(); pushTrainer()
    case "shift": shift(up: parts[1] == "up")
    case "difficulty": feel.difficulty = Double(parts[1])!; pushTrainer()
    case "partner":
      guard phase != 2, !partnerIsSessionTarget,
            let partner = PacePartner.partners(ftp: ftp, kg: kg).first(where: { $0.pace.rawValue == parts[1] }) else { break }
      group.changePartner(to: partner)
    case "bottle": if phase == 1 { _ = group.takeBottle() }
    case "leave": group.leaveEvent()
    case "rival": group.toggleRival(Int(parts[1])!)
    default: break
    }
  }

  /// The saved activity and the plan's part of it, as `finish()` makes them; nil under a minute.
  func finish() -> (activity: Activity, sessionTSS: Double?, compliance: WorkoutCompliance?)? {
    guard phase == 1 else { return nil }
    commands += director.commands(for: .released, feel: .off)
    phase = 2
    guard recorder.seconds >= 60 else { return nil }
    var activity = recorder.activity(name: event?.name ?? part?.template.name ?? route.name, sessionID: nil, ftp: ftp, profile: profile)
    activity.distanceM = ridden
    activity.elevationM = climbed
    activity.laps = lapMarks.isEmpty ? [] : recorder.laps(at: lapMarks)
    if !gearChanges.isEmpty { activity.gearChanges = gearChanges }
    var sessionTSS: Double?
    if let left = eventLeftSec, eventSessionID != nil, part == nil {
      sessionTSS = recorder.load(over: 0..<left, ftp: ftp, profile: profile)
    }
    var compliance: WorkoutCompliance?
    if let part {
      let span = part.startSec..<(part.endSec ?? recorder.seconds)
      if span != 0..<recorder.seconds { sessionTSS = recorder.load(over: span, ftp: ftp, profile: profile) }
      let power = recorder.power[span.clamped(to: 0..<recorder.power.count)]
      compliance = tracker.compliance(actualTSS: sessionTSS ?? activity.tss, plannedTSS: part.template.tss(for: .indoor),
                                      timeInZone: TrainingSummary.timeInZones(power: power, ftp: ftp))
    }
    return (activity, sessionTSS, compliance)
  }
}
