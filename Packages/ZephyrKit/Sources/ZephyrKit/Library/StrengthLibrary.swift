import Foundation

/// Cyclist-specific strength work: every exercise has a gym, home and no-equipment version.
public enum StrengthLibrary {
  public static let exercises: [Exercise] = [
    Exercise(
      id: "squat", pattern: .squat,
      gym: .init(name: "Back Squat", cue: "Brace, sit between the hips, drive up through the whole foot.", isLoaded: true),
      home: .init(name: "Goblet Squat", cue: "Hold the weight at your chest, elbows inside the knees.", isLoaded: true),
      none: .init(name: "Tempo Squat", cue: "Three seconds down, one second pause, fast up.", isLoaded: false)),
    Exercise(
      id: "deadlift", pattern: .hinge,
      gym: .init(name: "Trap-Bar Deadlift", cue: "Hips back, flat back, push the floor away.", isLoaded: true),
      home: .init(name: "Kettlebell Romanian Deadlift", cue: "Soft knees, hinge until you feel the hamstrings.", isLoaded: true),
      none: .init(name: "Single-Leg Hip Hinge", cue: "Reach long from head to heel, hips square.", isLoaded: false)),
    Exercise(
      id: "split-squat", pattern: .lunge,
      gym: .init(name: "Bulgarian Split Squat", cue: "Rear foot on a bench, front shin near vertical.", isLoaded: true),
      home: .init(name: "Dumbbell Reverse Lunge", cue: "Step back, drop the back knee, drive through the front heel.", isLoaded: true),
      none: .init(name: "Reverse Lunge", cue: "Controlled down, powerful up, stay tall.", isLoaded: false)),
    Exercise(
      id: "step-up", pattern: .stepUp,
      gym: .init(name: "Barbell Step-Up", cue: "Knee-height box, no push from the back leg.", isLoaded: true),
      home: .init(name: "Dumbbell Step-Up", cue: "A sturdy bench or stair; finish tall at the top.", isLoaded: true),
      none: .init(name: "Chair Step-Up", cue: "Slow on the way down, the working leg does it all.", isLoaded: false)),
    Exercise(
      id: "hip-thrust", pattern: .hip,
      gym: .init(name: "Barbell Hip Thrust", cue: "Shoulders on the bench, ribs down, squeeze at the top.", isLoaded: true),
      home: .init(name: "Dumbbell Hip Thrust", cue: "Weight on the hips, pause for a second at the top.", isLoaded: true),
      none: .init(name: "Single-Leg Glute Bridge", cue: "Push through the heel, keep the hips level.", isLoaded: false)),
    Exercise(
      id: "calf-raise", pattern: .calf,
      gym: .init(name: "Standing Calf Raise", cue: "Full range, pause at the top.", isLoaded: true),
      home: .init(name: "Single-Leg Calf Raise", cue: "Hold a dumbbell, heel below the step.", isLoaded: true),
      none: .init(name: "Single-Leg Calf Raise", cue: "On a step, slow on the way down.", isLoaded: false)),
    Exercise(
      id: "plank", pattern: .core,
      gym: .init(name: "Weighted Plank", cue: "Plate on the back, straight line from head to heel.", isLoaded: true),
      home: .init(name: "Plank", cue: "Elbows under shoulders, squeeze glutes and quads.", isLoaded: false),
      none: .init(name: "Plank", cue: "Elbows under shoulders, squeeze glutes and quads.", isLoaded: false)),
    Exercise(
      id: "side-plank", pattern: .core,
      gym: .init(name: "Side Plank", cue: "Hips high, top arm to the ceiling.", isLoaded: false),
      home: .init(name: "Side Plank", cue: "Hips high, top arm to the ceiling.", isLoaded: false),
      none: .init(name: "Side Plank", cue: "Hips high, top arm to the ceiling.", isLoaded: false)),
    Exercise(
      id: "anti-rotation", pattern: .core,
      gym: .init(name: "Cable Pallof Press", cue: "Press out and hold; don't let the cable turn you.", isLoaded: true),
      home: .init(name: "Band Pallof Press", cue: "Press out and hold; don't let the band turn you.", isLoaded: false),
      none: .init(name: "Bird Dog", cue: "Opposite arm and leg long, hips still.", isLoaded: false)),
    Exercise(
      id: "dead-bug", pattern: .core,
      gym: .init(name: "Dead Bug", cue: "Lower back pressed down, breathe out as you extend.", isLoaded: false),
      home: .init(name: "Dead Bug", cue: "Lower back pressed down, breathe out as you extend.", isLoaded: false),
      none: .init(name: "Dead Bug", cue: "Lower back pressed down, breathe out as you extend.", isLoaded: false)),
    Exercise(
      id: "box-jump", pattern: .plyometric,
      gym: .init(name: "Box Jump", cue: "Jump up, land soft, step down. Quality over height.", isLoaded: false),
      home: .init(name: "Squat Jump", cue: "Quarter squat, explode, land quietly.", isLoaded: false),
      none: .init(name: "Squat Jump", cue: "Quarter squat, explode, land quietly.", isLoaded: false)),
    Exercise(
      id: "skater", pattern: .plyometric,
      gym: .init(name: "Skater Bound", cue: "Bound sideways, stick each landing for a second.", isLoaded: false),
      home: .init(name: "Skater Bound", cue: "Bound sideways, stick each landing for a second.", isLoaded: false),
      none: .init(name: "Skater Bound", cue: "Bound sideways, stick each landing for a second.", isLoaded: false)),
    Exercise(
      id: "pogo", pattern: .plyometric,
      gym: .init(name: "Pogo Hops", cue: "Stiff ankles, quick contacts.", isLoaded: false),
      home: .init(name: "Pogo Hops", cue: "Stiff ankles, quick contacts.", isLoaded: false),
      none: .init(name: "Pogo Hops", cue: "Stiff ankles, quick contacts.", isLoaded: false)),
  ]

  public static let sessions: [StrengthSessionTemplate] = [
    StrengthSessionTemplate(
      id: "str-foundation-a", name: "Foundation A", phase: .foundation,
      summary: "Heavy squats and hinges with core: the base-phase staple.",
      exercises: [
        .init(exerciseID: "squat", sets: 4, reps: 6, rpe: 7.5, restSec: 150),
        .init(exerciseID: "deadlift", sets: 3, reps: 6, rpe: 7.5, restSec: 150),
        .init(exerciseID: "step-up", sets: 3, reps: 8, rpe: 7, restSec: 90),
        .init(exerciseID: "plank", sets: 3, reps: 45, isTimed: true, rpe: 6, restSec: 45),
        .init(exerciseID: "anti-rotation", sets: 2, reps: 10, rpe: 6, restSec: 45),
      ]),
    StrengthSessionTemplate(
      id: "str-foundation-b", name: "Foundation B", phase: .foundation,
      summary: "Single-leg strength and power for climbing and sprinting.",
      exercises: [
        .init(exerciseID: "box-jump", sets: 3, reps: 5, rpe: 6, restSec: 90),
        .init(exerciseID: "split-squat", sets: 3, reps: 8, rpe: 7.5, restSec: 120),
        .init(exerciseID: "hip-thrust", sets: 3, reps: 8, rpe: 7, restSec: 90),
        .init(exerciseID: "calf-raise", sets: 3, reps: 12, rpe: 7, restSec: 60),
        .init(exerciseID: "side-plank", sets: 2, reps: 30, isTimed: true, rpe: 6, restSec: 30),
        .init(exerciseID: "dead-bug", sets: 2, reps: 10, rpe: 5, restSec: 30),
      ]),
    StrengthSessionTemplate(
      id: "str-power", name: "Power", phase: .foundation,
      summary: "Plyometrics into heavy lifts: turns strength into watts.",
      exercises: [
        .init(exerciseID: "pogo", sets: 3, reps: 15, rpe: 5, restSec: 60),
        .init(exerciseID: "skater", sets: 3, reps: 6, rpe: 6, restSec: 60),
        .init(exerciseID: "squat", sets: 4, reps: 4, rpe: 8, restSec: 180),
        .init(exerciseID: "deadlift", sets: 3, reps: 4, rpe: 8, restSec: 180),
        .init(exerciseID: "plank", sets: 2, reps: 45, isTimed: true, rpe: 6, restSec: 45),
      ]),
    StrengthSessionTemplate(
      id: "str-maintenance", name: "Maintenance", phase: .maintenance,
      summary: "Short and heavy: keeps the strength without tiring your legs for the bike.",
      exercises: [
        .init(exerciseID: "squat", sets: 2, reps: 4, rpe: 8, restSec: 150),
        .init(exerciseID: "deadlift", sets: 2, reps: 4, rpe: 8, restSec: 150),
        .init(exerciseID: "box-jump", sets: 2, reps: 4, rpe: 6, restSec: 90),
        .init(exerciseID: "plank", sets: 2, reps: 40, isTimed: true, rpe: 6, restSec: 30),
      ]),
    StrengthSessionTemplate(
      id: "str-maintenance-single-leg", name: "Single-Leg Maintenance", phase: .maintenance,
      summary: "Single-leg work at low volume for balance between the legs.",
      exercises: [
        .init(exerciseID: "split-squat", sets: 2, reps: 6, rpe: 8, restSec: 120),
        .init(exerciseID: "step-up", sets: 2, reps: 6, rpe: 7.5, restSec: 90),
        .init(exerciseID: "hip-thrust", sets: 2, reps: 8, rpe: 7, restSec: 90),
        .init(exerciseID: "side-plank", sets: 2, reps: 30, isTimed: true, rpe: 6, restSec: 30),
      ]),
    StrengthSessionTemplate(
      id: "str-mobility", name: "Core & Mobility", phase: .mobility,
      summary: "Easy core work for recovery weeks.",
      exercises: [
        .init(exerciseID: "dead-bug", sets: 3, reps: 10, rpe: 4, restSec: 30),
        .init(exerciseID: "anti-rotation", sets: 2, reps: 10, rpe: 4, restSec: 30),
        .init(exerciseID: "side-plank", sets: 2, reps: 30, isTimed: true, rpe: 4, restSec: 30),
        .init(exerciseID: "hip-thrust", sets: 2, reps: 12, rpe: 4, restSec: 45),
      ]),
  ]

  private static let exercisesByID = Dictionary(uniqueKeysWithValues: exercises.map { ($0.id, $0) })
  private static let sessionsByID = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })

  public static func exercise(id: String) -> Exercise? { exercisesByID[id] }
  public static func session(id: String) -> StrengthSessionTemplate? { sessionsByID[id] }

  public static func sessions(for phase: StrengthPhase) -> [StrengthSessionTemplate] {
    sessions.filter { $0.phase == phase }
  }

  /// The session whose load is closest to `tss`, for weather swaps that should keep the week's load.
  public static func closest(toTSS tss: Double, preferring phase: StrengthPhase) -> StrengthSessionTemplate {
    let pool = sessions.filter { $0.phase != .mobility }
    let ranked = pool.sorted { lhs, rhs in
      let l = abs(lhs.estimatedTSS - tss) - (lhs.phase == phase ? 5 : 0)
      let r = abs(rhs.estimatedTSS - tss) - (rhs.phase == phase ? 5 : 0)
      return l < r
    }
    return ranked.first ?? sessions[0]
  }
}
