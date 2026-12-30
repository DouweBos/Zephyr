import Foundation

/// A Zwift workout file the backend built (`GET /api/plan/zwo`, `GET /api/workouts/:id/zwo`): written as it comes.
public struct ZwoFile: Codable, Hashable, Sendable {
  public var name: String
  /// The planned ride it is, or nil for a workout on its own.
  public var sessionId: String?
  public var xml: String

  public init(name: String, sessionId: String? = nil, xml: String) {
    self.name = name
    self.sessionId = sessionId
    self.xml = xml
  }
}

/// Keeps a folder of .zwo files in step with the files the backend built for the coming week's indoor sessions: writes
/// new ones, rewrites changed ones, deletes ones no longer planned. Zwift picks up `~/Documents/Zwift/Workouts/<zwift id>/`.
public struct ZwoFolderSync {
  public let directory: URL
  private let fileManager: FileManager

  public init(directory: URL, fileManager: FileManager = .default) {
    self.directory = directory
    self.fileManager = fileManager
  }

  public struct Result: Equatable, Sendable {
    public var written: [String] = []
    public var removed: [String] = []
  }

  @discardableResult
  public func sync(_ files: [ZwoFile]) throws -> Result {
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    var result = Result()
    var wanted = Set<String>()
    for file in files where Self.isSafe(file.name) {
      wanted.insert(file.name)
      let url = directory.appendingPathComponent(file.name)
      if (try? String(contentsOf: url, encoding: .utf8)) != file.xml {
        try file.xml.write(to: url, atomically: true, encoding: .utf8)
        result.written.append(file.name)
      }
    }
    // Only files Zephyr wrote are ever removed.
    for name in (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
    where name.hasPrefix("Zephyr-") && name.hasSuffix(".zwo") && !wanted.contains(name) {
      try fileManager.removeItem(at: directory.appendingPathComponent(name))
      result.removed.append(name)
    }
    return result
  }

  /// Writes one file beside the plan's, under a name the plan's sync never removes.
  public func write(_ file: ZwoFile) throws -> URL {
    guard Self.isSafe(file.name) else { throw CocoaError(.fileWriteInvalidFileName) }
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent(file.name)
    try file.xml.write(to: url, atomically: true, encoding: .utf8)
    return url
  }

  /// A plain file name ending in .zwo: nothing from the server writes outside the folder.
  static func isSafe(_ name: String) -> Bool {
    name.hasSuffix(".zwo") && !name.contains("/") && !name.hasPrefix(".")
  }
}
