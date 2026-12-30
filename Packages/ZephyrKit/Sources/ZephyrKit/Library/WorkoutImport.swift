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

  private enum CodingKeys: String, CodingKey { case format, notes, adjustedOpenSteps, workout }

  public init(format: Format, fileName: String = "", notes: [String], adjustedOpenSteps: Bool = false, workout: CustomWorkout) {
    self.format = format
    self.fileName = fileName
    self.notes = notes
    self.adjustedOpenSteps = adjustedOpenSteps
    self.workout = workout
  }

  public var name: String { workout.name }
  public var description: String { workout.notes }
  public var notation: String { workout.notation }
  public var steps: [WorkoutStep] { (try? WorkoutNotation.parse(notation)) ?? [] }

  /// The workout as it will be saved, under the given name and description.
  public func customWorkout(id: String = CustomWorkout.idPrefix + UUID().uuidString.lowercased(), name: String? = nil,
                            notes: String? = nil) -> CustomWorkout {
    CustomWorkout(id: id, name: (name ?? self.name).trimmingCharacters(in: .whitespacesAndNewlines), notation: notation,
                  notes: (notes ?? description).trimmingCharacters(in: .whitespacesAndNewlines))
  }
}
