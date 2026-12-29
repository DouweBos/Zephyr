import Foundation

/// The movement patterns a cyclist's strength work covers.
public enum MovementPattern: String, Codable, CaseIterable, Sendable {
  case squat, hinge, lunge, stepUp, core, plyometric, calf, hip

  public var title: String {
    switch self {
    case .squat: "Squat"
    case .hinge: "Deadlift"
    case .lunge: "Lunge"
    case .stepUp: "Step-up"
    case .core: "Core"
    case .plyometric: "Plyometrics"
    case .calf: "Calves"
    case .hip: "Hips"
    }
  }

  public var symbol: String {
    switch self {
    case .squat: "figure.strengthtraining.traditional"
    case .hinge: "figure.strengthtraining.functional"
    case .lunge: "figure.step.training"
    case .stepUp: "figure.stairs"
    case .core: "figure.core.training"
    case .plyometric: "figure.jumprope"
    case .calf: "figure.walk"
    case .hip: "figure.cooldown"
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
  public var summary: String
  public var exercises: [StrengthPrescription]
  /// A first-cycles session for riders new to lifting (8–12 reps, no jumps); the on-ramps plan these before the rest.
  public var novice: Bool?

  public init(
    id: String, name: String, phase: StrengthPhase, summary: String, exercises: [StrengthPrescription], novice: Bool? = nil
  ) {
    self.id = id
    self.name = name
    self.phase = phase
    self.summary = summary
    self.exercises = exercises
    self.novice = novice
  }

  public var isNovice: Bool { novice ?? false }

  /// Work plus rest, with ~3 s a rep and a 10-minute warm-up.
  public var durationMinutes: Int {
    let seconds = exercises.reduce(0) { total, item in
      let work = item.isTimed ? item.reps : item.reps * 3
      return total + item.sets * (work + item.restSec)
    }
    return 10 + Int((Double(seconds) / 60).rounded())
  }

  public var estimatedTSS: Double {
    StrengthLoad.estimate(minutes: durationMinutes, rpe: averageRPE)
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
  public var sets: [SetLog]

  public var id: String { exerciseID }

  public init(exerciseID: String, sets: [SetLog]) {
    self.exerciseID = exerciseID
    self.sets = sets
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
  public var updatedAt: Date

  public init(
    id: String = UUID().uuidString, templateID: String, performedAt: Date, durationMinutes: Int,
    exercises: [ExerciseLog], notes: String = "", sessionRPE: Double? = nil, updatedAt: Date = .now
  ) {
    self.id = id
    self.templateID = templateID
    self.performedAt = performedAt
    self.durationMinutes = durationMinutes
    self.exercises = exercises
    self.notes = notes
    self.sessionRPE = sessionRPE
    self.updatedAt = updatedAt
  }

  public var completedSets: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.completed).count } }
  public var totalVolumeKg: Double {
    exercises.reduce(0) { $0 + $1.sets.filter(\.completed).reduce(0) { $0 + $1.volumeKg } }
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
