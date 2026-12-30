import Foundation

/// A workout the rider built, kept in the catalog's own notation so it rides, exports and plans like any other.
/// Targets are shares of FTP, so it follows the rider's FTP as it changes.
public struct CustomWorkout: Codable, Hashable, Sendable, Identifiable {
  public static let idPrefix = "custom-"

  public var id: String
  public var name: String
  public var notation: String
  public var notes: String
  public var updatedAt: Date
  /// The workout as the backend expanded it; nil before it answers, or when the notation no longer rides.
  public var template: WorkoutTemplate?

  public init(
    id: String = CustomWorkout.idPrefix + UUID().uuidString.lowercased(), name: String, notation: String, notes: String = "",
    updatedAt: Date = .now, template: WorkoutTemplate? = nil
  ) {
    self.id = id
    self.name = name
    self.notation = notation
    self.notes = notes
    self.updatedAt = updatedAt
    self.template = template
  }

  public static func isCustom(_ id: String) -> Bool { id.hasPrefix(idPrefix) }
}
