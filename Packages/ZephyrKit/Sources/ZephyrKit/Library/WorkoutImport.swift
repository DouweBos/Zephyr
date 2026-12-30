import Foundation

/// A workout file the backend read into a draft of the rider's own (`POST /api/workouts/import`): Zwift (.zwo), ERG and
/// MRC course files, and FIT workouts, written in the catalog's notation, with a line for anything it couldn't keep.
public struct WorkoutImport: Decodable, Hashable, Sendable {
  public enum Format: String, CaseIterable, Codable, Sendable {
    case zwo, erg, mrc, fit

    public var title: String {
      switch self {
      case .zwo: "Zwift workout"
      case .erg: "ERG file"
      case .mrc: "MRC file"
      case .fit: "FIT workout"
      }
    }

    public init?(fileName: String) {
      self.init(rawValue: (fileName as NSString).pathExtension.lowercased())
    }
  }

  public var format: Format
  /// The file's name as the rider picked it; not part of the backend's answer.
  public var fileName = ""
  /// What wasn't kept as written, in riding order: one sentence each.
  public var notes: [String]
  /// Some steps ran until lap or a condition and were given a length, worth a look in the builder after saving.
  public var adjustedOpenSteps: Bool
  /// The draft, not yet saved: its name, notation and the file's description as notes.
  public var workout: CustomWorkout
  /// The draft as the backend expanded it; nil when it has no steps to ride.
  public var preview: WorkoutPreview?

  private enum CodingKeys: String, CodingKey { case format, notes, adjustedOpenSteps, workout, preview }

  public init(format: Format, fileName: String = "", notes: [String], adjustedOpenSteps: Bool = false, workout: CustomWorkout,
              preview: WorkoutPreview? = nil) {
    self.format = format
    self.fileName = fileName
    self.notes = notes
    self.adjustedOpenSteps = adjustedOpenSteps
    self.workout = workout
    self.preview = preview
  }

  public var name: String { workout.name }
  public var description: String { workout.notes }
  public var notation: String { workout.notation }
  public var template: WorkoutTemplate? { preview?.workout }
  public var steps: [WorkoutStep] { template?.steps(for: .indoor) ?? [] }

  /// The workout as it will be saved, under the given name and description.
  public func customWorkout(id: String = CustomWorkout.idPrefix + UUID().uuidString.lowercased(), name: String? = nil,
                            notes: String? = nil) -> CustomWorkout {
    CustomWorkout(id: id, name: (name ?? self.name).trimmingCharacters(in: .whitespacesAndNewlines), notation: notation,
                  notes: (notes ?? description).trimmingCharacters(in: .whitespacesAndNewlines), template: template)
  }
}

/// A draft in the builder as the backend read it (`POST /api/workouts/preview`): the notation it saves as, the
/// builder's blocks read back from it, and the workout expanded.
public struct WorkoutPreview: Decodable, Hashable, Sendable {
  public var notation: String
  public var blocks: [WorkoutBlock]
  public var workout: WorkoutTemplate

  public init(notation: String, blocks: [WorkoutBlock], workout: WorkoutTemplate) {
    self.notation = notation
    self.blocks = blocks
    self.workout = workout
  }
}
