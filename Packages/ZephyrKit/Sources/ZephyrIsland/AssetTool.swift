import Foundation
import ZephyrKit

/// The asset commands (`assets-list`, `-show`, `-check`, `-snapshot`) for the CLI and MCP server: the world's model
/// files with their checks, and stills from Zephyr World of those and of the app's code models (by `<kind>-<variant>`).
nonisolated public final class AssetTool {
  public let repository: URL?
  private var cached: AssetCatalog?

  public init(repository: URL?) {
    self.repository = repository
  }

  var catalog: AssetCatalog {
    if let cached { return cached }
    let made = repository.map { AssetCatalog(world: $0.appendingPathComponent("world")) } ?? AssetCatalog(assets: [])
    cached = made
    return made
  }

  public func run(_ name: String, args: DesignJSON) throws -> IslandTool.Output {
    switch name {
    case "assets-list":
      let category = try args["category"]?.string.map { c -> WorldAsset.Category in
        guard let value = WorldAsset.Category(rawValue: c) else { throw IslandEditor.EditError("no category \(c)") }
        return value
      }
      let assets = catalog.filtered(category: category, search: args["search"]?.string ?? "")
      return IslandTool.Output(json: .object([
        ("count", .number(Double(assets.count))), ("assets", .array(assets.map { summary($0) })),
        ("codeModels", .string("the app's code models render by <kind>-<variant> (house-2) from \(AssetLocations.modelsPath)")),
      ]))
    case "assets-show":
      let asset = try find(args)
      return IslandTool.Output(json: detail(asset))
    case "assets-check":
      let findings = args["id"]?.string != nil ? AssetChecks.check(try find(args)) : AssetChecks.check(catalog)
      let errors = findings.filter { $0.severity == .error }.count
      return IslandTool.Output(json: .object([
        ("ok", .bool(errors == 0)), ("errors", .number(Double(errors))),
        ("warnings", .number(Double(findings.count - errors))), ("findings", .array(findings.map(Self.finding))),
      ]))
    case "assets-snapshot":
      return try snapshot(args)
    default:
      throw IslandEditor.EditError("no asset command \(name)")
    }
  }

  func find(_ args: DesignJSON, key: String = "id") throws -> WorldAsset {
    guard let id = args[key]?.string else { throw IslandEditor.EditError("\(key) is required") }
    guard let asset = catalog.asset(id) else {
      let near = catalog.assets.map(\.id).filter { $0.localizedCaseInsensitiveContains(id) }.prefix(5)
      throw IslandEditor.EditError("no asset \(id)" + (near.isEmpty ? "" : "; did you mean \(near.joined(separator: ", "))?"))
    }
    return asset
  }

  func summary(_ a: WorldAsset) -> DesignJSON {
    var json = DesignJSON.object([
      ("id", .string(a.id)), ("category", .string(a.category.rawValue)),
      ("levels", .array(a.levels.map { .string("\($0.name) \($0.triangles)t \($0.vertices)v") })),
    ])
    if !a.variants.isEmpty { json["variants"] = .array(a.variants.map { .string($0.name) }) }
    if let r = a.replaces { json["replaces"] = .string(r) }
    return json
  }

  func detail(_ a: WorldAsset) -> DesignJSON {
    let levels = a.levels.map { l -> DesignJSON in
      var json = DesignJSON.object([
        ("name", .string(l.name)), ("triangles", .number(Double(l.triangles))), ("vertices", .number(Double(l.vertices))),
        ("size", .numbers([l.size.x, l.size.y, l.size.z].map { ($0 * 100).rounded() / 100 })),
        ("min", .numbers(l.min.map { ($0 * 100).rounded() / 100 })),
      ])
      if let file = l.file { json["file"] = .string(file) }
      if !l.textures.isEmpty { json["textures"] = .array(l.textures.map { .string("\($0.name) \($0.width)x\($0.height)") }) }
      return json
    }
    var json = summary(a)
    json["name"] = .string(a.name)
    json["levels"] = .array(levels)
    if !a.animations.isEmpty { json["animations"] = .array(a.animations.map { .string($0) }) }
    let budget = AssetChecks.budget(a.category)
    json["budget"] = .object([("triangles", .number(Double(budget.triangles))), ("vertices", .number(Double(budget.vertices))),
                              ("texture", .number(Double(budget.texture))),
                              ("height", .numbers([budget.height.lowerBound, budget.height.upperBound]))])
    json["findings"] = .array(AssetChecks.check(a).map(Self.finding))
    return json
  }

  static func finding(_ f: AssetChecks.Finding) -> DesignJSON {
    .object([("severity", .string(f.severity.rawValue)), ("code", .string(f.code)), ("asset", .string(f.asset)), ("message", .string(f.message))])
  }
}
