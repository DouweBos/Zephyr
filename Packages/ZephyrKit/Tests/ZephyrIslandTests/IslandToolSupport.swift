import Foundation
import Testing
import ZephyrKit

/// Runs the built `zephyr-island` on a scratch copy of the fixture design.
enum IslandToolSupport {
  static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  static let fixture = folder.appendingPathComponent("Fixtures/aeolia.json")
  static let goldens = folder.appendingPathComponent("Goldens")
  static var updating: Bool { ProcessInfo.processInfo.environment["ZEPHYR_UPDATE_GOLDENS"] != nil }

  static var binary: URL {
    let fromBundle = Bundle.allBundles.first { $0.bundlePath.hasSuffix(".xctest") }.map {
      $0.bundleURL.deletingLastPathComponent().appendingPathComponent("zephyr-island")
    }
    if let fromBundle, FileManager.default.isExecutableFile(atPath: fromBundle.path) { return fromBundle }
    // From the repository root, SwiftPM's debug products.
    var root = folder
    for _ in 0..<4 { root.deleteLastPathComponent() }
    return root.appendingPathComponent(".build/debug/zephyr-island")
  }

  /// A fresh copy of the fixture in its own folder; the journal is keyed by its path, so each copy starts clean.
  static func scratchDesign() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-island-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent("aeolia.json")
    try FileManager.default.copyItem(at: fixture, to: url)
    return url
  }

  @discardableResult
  static func run(_ arguments: [String], stdin: String? = nil) throws -> (status: Int32, out: String, err: String) {
    let process = Process()
    process.executableURL = binary
    process.arguments = arguments
    let out = Pipe(), err = Pipe(), input = Pipe()
    process.standardOutput = out
    process.standardError = err
    process.standardInput = input
    try process.run()
    if let stdin { input.fileHandleForWriting.write(Data(stdin.utf8)) }
    try input.fileHandleForWriting.close()
    let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
  }

  /// Compares with a golden file, or writes it with `ZEPHYR_UPDATE_GOLDENS=1`.
  static func matchGolden(_ text: String, _ name: String) throws {
    let url = goldens.appendingPathComponent(name)
    if updating || !FileManager.default.fileExists(atPath: url.path) {
      try text.write(to: url, atomically: true, encoding: .utf8)
      return
    }
    let golden = try String(contentsOf: url, encoding: .utf8)
    #expect(text == golden, "\(name) differs from its golden; rerun with ZEPHYR_UPDATE_GOLDENS=1 if that's intended")
  }

  /// A reply with what depends on the ground (route lengths and climbing) and the scratch path taken out.
  static func stable(_ json: DesignJSON) -> DesignJSON {
    var out = json
    if out["saved"]?.string != nil { out["saved"] = .string("<design>") }
    if let routes = out["routes"]?.array { out["routes"] = .array(routes.compactMap { $0["id"] }) }
    return out
  }
}
