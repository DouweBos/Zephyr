import Foundation

/// What a movement trains: the library groups exercises by it and offers substitutes of the same pattern.
public enum MovementPattern: String, Codable, CaseIterable, Sendable {
  case squat, hinge, lunge, stepUp, horizontalPush, verticalPush, horizontalPull, verticalPull, carry
  case antiExtension, antiRotation, antiLateralFlexion, rotation, hip, calf, upperBack, grip, plyometric, mobility

  public var title: String {
    switch self {
    case .squat: "Squat"
    case .hinge: "Hinge"
    case .lunge: "Lunge"
    case .stepUp: "Step-up"
    case .horizontalPush: "Horizontal push"
    case .verticalPush: "Vertical push"
    case .horizontalPull: "Horizontal pull"
    case .verticalPull: "Vertical pull"
    case .carry: "Carry"
    case .antiExtension: "Anti-extension"
    case .antiRotation: "Anti-rotation"
    case .antiLateralFlexion: "Anti-side bend"
    case .rotation: "Rotation"
    case .hip: "Hips & glutes"
    case .calf: "Calves"
    case .upperBack: "Upper back"
    case .grip: "Grip"
    case .plyometric: "Power"
    case .mobility: "Mobility"
    }
  }

  public var symbol: String {
    switch self {
    case .squat: "figure.strengthtraining.traditional"
    case .hinge: "figure.strengthtraining.functional"
    case .lunge: "figure.step.training"
    case .stepUp: "figure.stairs"
    case .horizontalPush: "figure.cross.training"
    case .verticalPush: "dumbbell"
    case .horizontalPull: "figure.rower"
    case .verticalPull: "figure.climbing"
    case .carry: "suitcase"
    case .antiExtension: "figure.core.training"
    case .antiRotation: "figure.pilates"
    case .antiLateralFlexion: "figure.barre"
    case .rotation: "figure.golf"
    case .hip: "figure.cooldown"
    case .calf: "figure.walk"
    case .upperBack: "figure.arms.open"
    case .grip: "hand.raised"
    case .plyometric: "figure.jumprope"
    case .mobility: "figure.flexibility"
    }
  }
}

/// What a session works, as the library filters it; the plan's staple is whole body.
public enum StrengthFocus: String, Codable, CaseIterable, Sendable, Identifiable {
  case wholeBody, lowerBody, upperBody, posteriorChain, power, core, mobility

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .wholeBody: "Whole body"
    case .lowerBody: "Lower body"
    case .upperBody: "Upper body"
    case .posteriorChain: "Posterior chain"
    case .power: "Power"
    case .core: "Core"
    case .mobility: "Mobility"
    }
  }

  public var symbol: String {
    switch self {
    case .wholeBody: "figure.strengthtraining.traditional"
    case .lowerBody: "figure.step.training"
    case .upperBody: "figure.cross.training"
    case .posteriorChain: "figure.rower"
    case .power: "figure.jumprope"
    case .core: "figure.core.training"
    case .mobility: "figure.flexibility"
    }
  }
}

/// One exercise as done with a given kind of equipment.
public struct ExerciseVariant: Codable, Hashable, Sendable {
  public var name: String
  public var cue: String
  /// False for bodyweight movements, where the log only counts reps.
  public var isLoaded: Bool

  public init(name: String, cue: String, isLoaded: Bool) {
    self.name = name
    self.cue = cue
    self.isLoaded = isLoaded
  }
}

public struct Exercise: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  public var pattern: MovementPattern
  public var variants: [Equipment: ExerciseVariant]

  public init(id: String, pattern: MovementPattern, gym: ExerciseVariant, home: ExerciseVariant, none: ExerciseVariant) {
    self.id = id
    self.pattern = pattern
    self.variants = [.gym: gym, .home: home, .none: none]
  }

  public func variant(for equipment: Equipment) -> ExerciseVariant {
    variants[equipment] ?? variants[.none] ?? ExerciseVariant(name: id, cue: "", isLoaded: false)
  }
}

/// Sets and reps for one exercise within a session.
public struct StrengthPrescription: Codable, Hashable, Sendable, Identifiable {
  public var exerciseID: String
  public var sets: Int
  /// Reps per set; for holds (planks) this is seconds.
  public var reps: Int
  public var isTimed: Bool
  /// Target effort, 1–10.
  public var rpe: Double
  public var restSec: Int

  public var id: String { exerciseID }

  public init(exerciseID: String, sets: Int, reps: Int, isTimed: Bool = false, rpe: Double, restSec: Int) {
    self.exerciseID = exerciseID
    self.sets = sets
    self.reps = reps
    self.isTimed = isTimed
    self.rpe = rpe
    self.restSec = restSec
  }
}

public enum StrengthPhase: String, Codable, Sendable {
  /// Base weeks: building strength, 1–2 sessions.
  case foundation
  /// Build weeks: keeping it with low volume, heavy and short.
  case maintenance
  /// Recovery weeks: mobility and core only.
  case mobility

  public var title: String {
    switch self {
    case .foundation: "Foundation"
    case .maintenance: "Maintenance"
    case .mobility: "Mobility"
    }
  }
}

public struct StrengthSessionTemplate: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  public var name: String
  public var phase: StrengthPhase
  public var focus: StrengthFocus
  public var summary: String
  public var exercises: [StrengthPrescription]
  /// A first-cycles session for riders new to lifting (8–12 reps, no jumps); the on-ramps plan these before the rest.
  public var novice: Bool?
  /// Written for this equipment only (the bodyweight sessions); nil suits any.
  public var equipment: [Equipment]?
  /// Length and load as the backend serves them, so the app doesn't score the session itself.
  public var servedMinutes: Int?
  public var servedTSS: Double?

  enum CodingKeys: String, CodingKey {
    case id, name, phase, focus, summary, exercises, novice, equipment
    case servedMinutes = "durationMinutes", servedTSS = "tss"
  }

  public init(
    id: String, name: String, phase: StrengthPhase, focus: StrengthFocus = .wholeBody, summary: String,
    exercises: [StrengthPrescription], novice: Bool? = nil, equipment: [Equipment]? = nil
  ) {
    self.id = id
    self.name = name
    self.phase = phase
    self.focus = focus
    self.summary = summary
    self.exercises = exercises
    self.novice = novice
    self.equipment = equipment
  }

  public var isNovice: Bool { novice ?? false }
  public var totalSets: Int { exercises.reduce(0) { $0 + $1.sets } }

  /// Work plus rest, with ~3 s a rep and a 10-minute warm-up.
  public var durationMinutes: Int {
    if let servedMinutes { return servedMinutes }
    let seconds = exercises.reduce(0) { total, item in
      let work = item.isTimed ? item.reps : item.reps * 3
      return total + item.sets * (work + item.restSec)
    }
    return 10 + Int((Double(seconds) / 60).rounded())
  }

  public var estimatedTSS: Double {
    servedTSS ?? StrengthLoad.estimate(minutes: durationMinutes, rpe: averageRPE)
  }

  public var averageRPE: Double {
    guard !exercises.isEmpty else { return 0 }
    let sets = exercises.reduce(0) { $0 + $1.sets }
    return exercises.reduce(0.0) { $0 + $1.rpe * Double($1.sets) } / Double(max(sets, 1))
  }
}

/// One logged set.
public struct SetLog: Codable, Hashable, Sendable, Identifiable {
  public var id: UUID
  public var reps: Int
  public var weightKg: Double
  public var rpe: Double?
  public var completed: Bool

  public init(id: UUID = UUID(), reps: Int, weightKg: Double, rpe: Double? = nil, completed: Bool = true) {
    self.id = id
    self.reps = reps
    self.weightKg = weightKg
    self.rpe = rpe
    self.completed = completed
  }

  public var volumeKg: Double { Double(reps) * weightKg }
}

public struct ExerciseLog: Codable, Hashable, Sendable, Identifiable {
  public var exerciseID: String
  /// Holds and carries: each set's reps are seconds.
  public var isTimed: Bool?
  /// Skipped in the session: none of its sets count.
  public var skipped: Bool?
  /// The session's exercise this one stood in for.
  public var replaces: String?
  public var sets: [SetLog]

  public var id: String { exerciseID }

  public init(exerciseID: String, sets: [SetLog], isTimed: Bool? = nil, skipped: Bool? = nil, replaces: String? = nil) {
    self.exerciseID = exerciseID
    self.sets = sets
    self.isTimed = isTimed
    self.skipped = skipped
    self.replaces = replaces
  }
}

/// A finished strength session, as logged: sets × reps × weight.
public struct StrengthLog: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  public var templateID: String
  public var performedAt: Date
  public var durationMinutes: Int
  public var exercises: [ExerciseLog]
  public var notes: String
  /// One effort rating (1–10) for the whole session, the session-RPE method.
  public var sessionRPE: Double?
  /// Where it was done, so progression compares like with like.
  public var equipment: Equipment?
  public var updatedAt: Date

  public init(
    id: String = UUID().uuidString, templateID: String, performedAt: Date, durationMinutes: Int,
    exercises: [ExerciseLog], notes: String = "", sessionRPE: Double? = nil, equipment: Equipment? = nil,
    updatedAt: Date = .now
  ) {
    self.equipment = equipment
    self.id = id
    self.templateID = templateID
    self.performedAt = performedAt
    self.durationMinutes = durationMinutes
    self.exercises = exercises
    self.notes = notes
    self.sessionRPE = sessionRPE
    self.updatedAt = updatedAt
  }

  public var completedSets: Int {
    exercises.filter { $0.skipped != true }.reduce(0) { $0 + $1.sets.filter(\.completed).count }
  }
  /// Holds and carries count seconds, not reps, so they add no volume.
  public var totalVolumeKg: Double {
    exercises.filter { $0.skipped != true && $0.isTimed != true }
      .reduce(0) { $0 + $1.sets.filter(\.completed).reduce(0) { $0 + $1.volumeKg } }
  }
}

/// Training stress for strength work, so it counts toward fatigue alongside rides.
public enum StrengthLoad {
  /// Session-RPE scaled to TSS: an hour at RPE 10 equals an hour at FTP (100), until the rider's own rides calibrate it.
  public static func estimate(minutes: Int, rpe: Double, calibration: RPECalibration = .conventional) -> Double {
    Double(minutes) / 60 * calibration.tssPerHour(rpe: rpe)
  }

  /// From a log: the session RPE, else the average set RPE, else the prescribed one. No extra for heavy weights:
  /// session RPE already rises with load.
  public static func estimate(
    log: StrengthLog, template: StrengthSessionTemplate?, calibration: RPECalibration = .conventional
  ) -> Double {
    let sets = log.exercises.flatMap(\.sets).filter(\.completed)
    guard !sets.isEmpty else { return 0 }
    let rated = sets.compactMap(\.rpe)
    let rpe = log.sessionRPE ?? (rated.isEmpty ? template?.averageRPE ?? 7 : rated.reduce(0, +) / Double(rated.count))
    let plannedSets = template?.exercises.reduce(0) { $0 + $1.sets } ?? sets.count
    let completion = min(Double(sets.count) / Double(max(plannedSets, 1)), 1.2)
    return estimate(minutes: log.durationMinutes, rpe: rpe, calibration: calibration) * max(completion, 0.3)
  }
}
