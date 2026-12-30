import Foundation
import ZephyrKit

nonisolated extension AssetTool {
  /// Godot: $GODOT, else the app in /Applications.
  static var godot: URL {
    URL(fileURLWithPath: ProcessInfo.processInfo.environment["GODOT"] ?? "/Applications/Godot.app/Contents/MacOS/Godot")
  }

  func snapshot(_ args: DesignJSON) throws -> IslandTool.Output {
    guard let world = repository?.appendingPathComponent("world") else { throw IslandEditor.EditError("no world/ folder: run inside the repository") }
    guard FileManager.default.isExecutableFile(atPath: Self.godot.path) else {
      throw IslandEditor.EditError("Godot isn't at \(Self.godot.path): brew install --cask godot, or set GODOT")
    }
    if let id = args["id"]?.string, catalog.asset(id) == nil, args["compare"] == nil {
      return try galleryShot(id, args: args, world: world)
    }
    let asset = try find(args)
    var assets = [asset]
    if args["compare"]?.string != nil { assets.append(try find(args, key: "compare")) }
    var spec = AssetViewerSpec(assets: assets)
    if let v = args["variant"]?.string {
      guard asset.variants.contains(where: { $0.name == v }) else {
        throw IslandEditor.EditError("\(asset.id) has no variant \(v); it has \(asset.variants.map(\.name).joined(separator: ", "))")
      }
      spec.variants[asset.id] = v
    }
    func pick(_ key: String, _ allowed: [String]) throws -> String? {
      guard let value = args[key]?.string else { return nil }
      guard allowed.contains(value) else { throw IslandEditor.EditError("\(key) is one of \(allowed.joined(separator: ", "))") }
      return value
    }
    spec.angle = try pick("angle", AssetViewerSpec.angles) ?? spec.angle
    spec.levels = try pick("levels", AssetViewerSpec.levelViews) ?? spec.levels
    spec.time = try pick("time", AssetViewerSpec.times) ?? spec.time
    spec.weather = try pick("weather", AssetViewerSpec.weathers) ?? spec.weather
    spec.backdrop = try pick("backdrop", ["ground", "plain"]) ?? spec.backdrop
    spec.wireframe = args["wireframe"]?.bool ?? false
    let size = try Self.size(args)
    spec.shot = URL(fileURLWithPath: args["out"]?.string ?? IslandTool.temporaryPNG()).standardizedFileURL.path
    let specURL = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-asset-\(UUID().uuidString).json")
    try spec.json.write(to: specURL)
    defer { try? FileManager.default.removeItem(at: specURL) }
    try? FileManager.default.removeItem(atPath: spec.shot!)
    try Self.importIfNeeded(world)
    let log = try Self.runGodot(["--path", world.path, "--resolution", "\(size[0])x\(size[1])", "res://scenes/asset_viewer.tscn",
                                 "--", "--spec=\(specURL.path)"], timeout: 180)
    guard let png = FileManager.default.contents(atPath: spec.shot!) else {
      let errors = log.split(separator: "\n").filter { $0.contains("ERROR") }.prefix(5).joined(separator: "\n")
      throw IslandEditor.EditError("Zephyr World saved no still" + (errors.isEmpty ? "" : ":\n" + errors))
    }
    return IslandTool.Output(json: .object([
      ("ok", .bool(true)), ("out", .string(spec.shot!)), ("assets", .array(assets.map { .string($0.id) })),
      ("width", .number(Double(size[0]))), ("height", .number(Double(size[1]))),
    ]), png: png)
  }

  /// A code model through Zephyr World's gallery (world/scenes/gallery.tscn), from the meshes crate's models message.
  func galleryShot(_ id: String, args: DesignJSON, world: URL) throws -> IslandTool.Output {
    guard let models = repository?.appendingPathComponent(AssetLocations.modelsPath), FileManager.default.fileExists(atPath: models.path) else {
      throw IslandEditor.EditError(
        "no model file \(id), and no code models to look in: run `cargo run -p meshes --example models` for \(AssetLocations.modelsPath)")
    }
    let size = try Self.size(args)
    let angle = args["angle"]?.string ?? "three-quarter"
    guard ["front", "three-quarter", "side", "top"].contains(angle) else {
      throw IslandEditor.EditError("a code model's angle is front, three-quarter, side or top")
    }
    let out = URL(fileURLWithPath: args["out"]?.string ?? IslandTool.temporaryPNG()).standardizedFileURL.path
    try? FileManager.default.removeItem(atPath: out)
    try Self.importIfNeeded(world)
    let log = try Self.runGodot(["--path", world.path, "--resolution", "\(size[0])x\(size[1])", "res://scenes/gallery.tscn", "--",
                                 "--models=\(models.path)", "--model=\(id)", "--angle=\(angle)", "--shot=\(out)"], timeout: 180)
    guard let png = FileManager.default.contents(atPath: out) else {
      let errors = log.split(separator: "\n").filter { $0.contains("ERROR") && !$0.contains("zephyr_world_host") }.prefix(3)
      throw IslandEditor.EditError("no asset \(id) among the files or code models" + (errors.isEmpty ? "" : ":\n" + errors.joined(separator: "\n")))
    }
    return IslandTool.Output(json: .object([("ok", .bool(true)), ("out", .string(out)), ("assets", .array([.string(id)])),
                                            ("source", .string("code")),
                                            ("width", .number(Double(size[0]))), ("height", .number(Double(size[1])))]), png: png)
  }

  static func size(_ args: DesignJSON) throws -> [Int] {
    let size = (args["size"]?.string ?? "960x640").split(separator: "x").compactMap { Int($0) }
    guard size.count == 2, (64...4096).contains(size[0]), (64...4096).contains(size[1]) else { throw IslandEditor.EditError("size is WIDTHxHEIGHT") }
    return size
  }

  static func importIfNeeded(_ world: URL) throws {
    guard !FileManager.default.fileExists(atPath: world.appendingPathComponent(".godot").path) else { return }
    _ = try runGodot(["--headless", "--path", world.path, "--import"], timeout: 900)
  }

  /// Runs Godot to the end (or `timeout` seconds), returning what it printed.
  static func runGodot(_ arguments: [String], timeout: TimeInterval) throws -> String {
    let process = Process()
    process.executableURL = godot
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    var output = Data()
    let reading = Thread { output = pipe.fileHandleForReading.readDataToEndOfFile() }
    reading.start()
    let deadline = Date().addingTimeInterval(timeout)
    while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
    if process.isRunning { process.terminate() }
    process.waitUntilExit()
    while reading.isExecuting { Thread.sleep(forTimeInterval: 0.05) }
    return String(bytes: output, encoding: .utf8) ?? ""
  }
}
