import Foundation
import ZephyrKit

/// `zephyr-island <command> [key=value …] [--args '<json>'] [--design <file>] [--dry-run] [--compact]`, or
/// `zephyr-island mcp [--design <file>] [--no-autosave]` to serve the same commands as MCP tools over stdio.
public enum IslandCLI {
  public static let usage = """
    zephyr-island: edit Aeolia's design (aeolia.json) from the command line or as an MCP server.

      zephyr-island <command> [key=value …] [--args '<json>' | --args -] [--design <file>] [--dry-run] [--compact]
      zephyr-island mcp [--design <file>] [--no-autosave]
      zephyr-island assets list|show <id>|check [<id>]|snapshot <id> [--angle a] [--variant v] [--compare <id>] [--out png]
      zephyr-island help [<command>]      a command's arguments as a JSON schema
      zephyr-island tools                 every command as MCP would list it

    Values in key=value are JSON where they parse (x=-3.1, path=[[1,2]], patched=true) and strings otherwise.
    Edits save the file straight away (not with --dry-run) and print what they changed; undo and redo work between
    runs. The design is --design, $ZEPHYR_ISLAND_DESIGN, or the repository's own found from the current folder.
    Exit codes: 0 done, 1 the command failed, 2 bad usage, 3 validate found errors.

    """

  public static func main(_ arguments: [String]) -> Int32 {
    let args = Array(arguments.dropFirst())
    if args.isEmpty || args.contains("-h") || args.contains("--help") {
      print(usage + commandList())
      return args.isEmpty ? 2 : 0
    }
    var command: String?, extra: [String] = []
    var design: String?, json: String?, dryRun = false, compact = false, autosave = true
    var pairs: [(String, DesignJSON)] = []
    var i = 0
    while i < args.count {
      let a = args[i]
      switch a {
      case "--design", "--args":
        guard i + 1 < args.count else { return fail("\(a) needs a value", code: 2) }
        if a == "--design" { design = args[i + 1] } else { json = args[i + 1] }
        i += 1
      case _ where assetOptions.contains(a):
        guard i + 1 < args.count else { return fail("\(a) needs a value", code: 2) }
        pairs.append((String(a.dropFirst(2)), (try? DesignJSON(parsing: args[i + 1])) ?? .string(args[i + 1])))
        i += 1
      case "--wireframe": pairs.append(("wireframe", .bool(true)))
      case "--dry-run": dryRun = true
      case "--compact": compact = true
      case "--no-autosave": autosave = false
      default:
        guard !a.hasPrefix("-") else { return fail("unknown option \(a)", code: 2) }
        guard let eq = a.firstIndex(of: "=") else {
          if command == nil { command = a } else { extra.append(a) }
          i += 1
          continue
        }
        let key = String(a[..<eq]), raw = String(a[a.index(after: eq)...])
        pairs.append((key, (try? DesignJSON(parsing: raw)) ?? .string(raw)))
      }
      i += 1
    }

    guard let command else { return fail("no command\n\n" + commandList(), code: 2) }
    switch command {
    case "help":
      guard let name = extra.first, let spec = IslandCommand.named(name) else {
        print(usage + commandList())
        return 0
      }
      print(DesignJSON.object([("command", .string(spec.name)), ("summary", .string(spec.summary)), ("args", spec.schema)]).pretty)
      return 0
    case "tools":
      print(DesignJSON.array(IslandMCPServer.tools).pretty)
      return 0
    default:
      break
    }

    if command == "assets" {
      return assets(extra, json: json, pairs: pairs, design: design, compact: compact)
    }

    guard let url = design.map({ URL(fileURLWithPath: $0) }) ?? IslandTool.defaultDesign() else {
      return fail("no design: pass --design <file> or run inside the Zephyr repository", code: 2)
    }
    cacheGround()
    let tool: IslandTool
    do { tool = try IslandTool(designURL: url, journal: command != "mcp", autosave: autosave) } catch {
      return fail("couldn't open \(url.path): \(error.localizedDescription)", code: 1)
    }
    if command == "mcp" {
      IslandMCPServer(tool: tool).serve()
      return 0
    }
    guard IslandCommand.named(command) != nil else { return fail("no command \(command)\n\n" + commandList(), code: 2) }
    guard extra.isEmpty else { return fail("unexpected argument \(extra[0]); arguments are key=value", code: 2) }

    var argument = DesignJSON.object([])
    if let json {
      let text = json == "-" ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : json
      do { argument = try DesignJSON(parsing: text) } catch { return fail("--args isn't JSON: \(error)", code: 2) }
    }
    for (key, value) in pairs { argument[key] = value }
    let output = tool.run(command, args: argument, dryRun: dryRun)
    print(compact ? output.json.compact : output.json.pretty)
    if output.isError { return 1 }
    if command == "validate", output.json["ok"]?.bool == false { return 3 }
    return 0
  }

  static let assetOptions: Set<String> = ["--angle", "--variant", "--out", "--compare", "--time", "--weather", "--levels",
                                          "--size", "--backdrop", "--category", "--search"]

  /// `assets <list|show|check|snapshot> [<id>]`: the asset viewer's commands, which need no design file.
  static func assets(_ extra: [String], json: String?, pairs: [(String, DesignJSON)], design: String?, compact: Bool) -> Int32 {
    guard let sub = extra.first, IslandCommand.named("assets-\(sub)") != nil else {
      return fail("assets list|show <id>|check [<id>]|snapshot <id>", code: 2)
    }
    var argument = DesignJSON.object([])
    if let json {
      do { argument = try DesignJSON(parsing: json) } catch { return fail("--args isn't JSON: \(error)", code: 2) }
    }
    if extra.count > 1 { argument["id"] = .string(extra[1]) }
    guard extra.count <= 2 else { return fail("unexpected argument \(extra[2])", code: 2) }
    for (key, value) in pairs { argument[key] = value }
    let start = design.map { URL(fileURLWithPath: $0).deletingLastPathComponent() } ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let tool = AssetTool(repository: AssetLocations.repository(from: start))
    do {
      let output = try tool.run("assets-\(sub)", args: argument)
      print(compact ? output.json.compact : output.json.pretty)
      return sub == "check" && output.json["ok"]?.bool == false ? 3 : 0
    } catch {
      print(DesignJSON.object([("ok", .bool(false)), ("error", .string(error.localizedDescription))]).pretty)
      return 1
    }
  }

  /// Grids of the island's ground are kept between runs, keyed to this build of the tool.
  static func cacheGround() {
    let binary = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
    let date = (try? binary.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
    IslandPreview.cacheGround(in: caches.appendingPathComponent("zephyr-island/ground"), salt: "\(date.timeIntervalSince1970)")
  }

  static func commandList() -> String {
    func lines(_ kind: IslandCommand.Kind) -> String {
      IslandCommand.all.filter { $0.kind == kind }.map { "  \($0.name.padding(toLength: 24, withPad: " ", startingAt: 0))\($0.summary)" }
        .joined(separator: "\n")
    }
    return "Edits:\n\(lines(.edit))\n\nQueries:\n\(lines(.query))\n\nSession:\n\(lines(.session))\n\nAssets:\n\(lines(.asset))\n"
  }

  static func fail(_ message: String, code: Int32) -> Int32 {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    return code
  }
}
