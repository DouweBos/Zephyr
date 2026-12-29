import Foundation

/// What a binary glTF (`.glb`) model holds, read without a renderer: its triangles, vertices, bounds in metres (as
/// its nodes place its meshes), textures with their pixel sizes, and animations; enough to vet a model file.
nonisolated public struct GLBModel: Sendable, Equatable {
  public struct Texture: Sendable, Equatable {
    public let name: String
    public let width: Int, height: Int
  }

  public var triangles = 0
  public var vertices = 0
  public var meshes = 0
  /// The model's box, metres, y up as glTF has it.
  public var min = SIMD3<Double>(repeating: .infinity)
  public var max = SIMD3<Double>(repeating: -.infinity)
  public var textures: [Texture] = []
  public var animations: [String] = []
  public var materials: [String] = []

  public var size: SIMD3<Double> { min.x.isFinite ? max - min : .zero }

  public struct ReadError: Error, LocalizedError, Equatable {
    public let message: String
    public var errorDescription: String? { message }
  }

  public init(contentsOf url: URL) throws {
    try self.init(data: Data(contentsOf: url), folder: url.deletingLastPathComponent())
  }

  public init(data: Data, folder: URL? = nil) throws {
    guard data.count >= 20, data.prefix(4) == Data("glTF".utf8) else { throw ReadError(message: "not a binary glTF file") }
    func u32(_ at: Int) -> Int { Int(data.subdata(in: at..<at + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }) }
    guard u32(4) == 2 else { throw ReadError(message: "glTF version \(u32(4)), not 2") }
    var at = 12, json: [String: Any]?, bin = Data()
    while at + 8 <= data.count {
      let length = u32(at), type = u32(at + 4)
      guard at + 8 + length <= data.count else { throw ReadError(message: "a chunk runs past the file's end") }
      let chunk = data.subdata(in: at + 8..<at + 8 + length)
      if type == 0x4E4F_534A { json = try JSONSerialization.jsonObject(with: chunk) as? [String: Any] }
      if type == 0x004E_4942 { bin = chunk }
      at += 8 + length
    }
    guard let json else { throw ReadError(message: "no JSON chunk") }
    try read(json, bin: bin, folder: folder)
  }

  private mutating func read(_ json: [String: Any], bin: Data, folder: URL?) throws {
    let accessors = json["accessors"] as? [[String: Any]] ?? []
    let meshes = json["meshes"] as? [[String: Any]] ?? []
    let nodes = json["nodes"] as? [[String: Any]] ?? []
    self.meshes = meshes.count
    materials = (json["materials"] as? [[String: Any]] ?? []).enumerated().map { k, m in m["name"] as? String ?? "material \(k)" }
    animations = (json["animations"] as? [[String: Any]] ?? []).enumerated().map { k, a in a["name"] as? String ?? "animation \(k)" }
    // Each mesh counted once per node that draws it, placed by that node's transform.
    let scenes = json["scenes"] as? [[String: Any]] ?? []
    let roots = (scenes.first?["nodes"] as? [Int]) ?? Array(nodes.indices)
    var stack = roots.map { ($0, Matrix.identity) }
    while let (index, parent) = stack.popLast() {
      guard index < nodes.count else { continue }
      let node = nodes[index], transform = parent * Matrix(node: node)
      if let m = node["mesh"] as? Int, m < meshes.count {
        for primitive in meshes[m]["primitives"] as? [[String: Any]] ?? [] {
          count(primitive, accessors: accessors, transform: transform)
        }
      }
      stack += (node["children"] as? [Int] ?? []).map { ($0, transform) }
    }
    textures = Self.textures(json, bin: bin, folder: folder)
  }

  private mutating func count(_ primitive: [String: Any], accessors: [[String: Any]], transform: Matrix) {
    guard let attributes = primitive["attributes"] as? [String: Int], let p = attributes["POSITION"], p < accessors.count else { return }
    let positions = accessors[p]
    let n = positions["count"] as? Int ?? 0
    vertices += n
    let mode = primitive["mode"] as? Int ?? 4
    let indexCount = (primitive["indices"] as? Int).flatMap { $0 < accessors.count ? accessors[$0]["count"] as? Int : nil } ?? n
    triangles += mode == 4 ? indexCount / 3 : mode == 5 || mode == 6 ? Swift.max(0, indexCount - 2) : 0
    guard let lo = positions["min"] as? [Double], let hi = positions["max"] as? [Double], lo.count == 3, hi.count == 3 else { return }
    for corner in 0..<8 {
      let c = SIMD3(corner & 1 == 0 ? lo[0] : hi[0], corner & 2 == 0 ? lo[1] : hi[1], corner & 4 == 0 ? lo[2] : hi[2])
      let q = transform.apply(c)
      min = SIMD3(Swift.min(min.x, q.x), Swift.min(min.y, q.y), Swift.min(min.z, q.z))
      max = SIMD3(Swift.max(max.x, q.x), Swift.max(max.y, q.y), Swift.max(max.z, q.z))
    }
  }

  private static func textures(_ json: [String: Any], bin: Data, folder: URL?) -> [Texture] {
    let views = json["bufferViews"] as? [[String: Any]] ?? []
    return (json["images"] as? [[String: Any]] ?? []).enumerated().compactMap { k, image in
      let name = image["name"] as? String ?? image["uri"] as? String ?? "image \(k)"
      var bytes: Data?
      if let v = image["bufferView"] as? Int, v < views.count {
        let offset = views[v]["byteOffset"] as? Int ?? 0, length = views[v]["byteLength"] as? Int ?? 0
        if offset + length <= bin.count { bytes = bin.subdata(in: offset..<offset + length) }
      } else if let uri = image["uri"] as? String, !uri.hasPrefix("data:"), let folder {
        bytes = try? Data(contentsOf: folder.appendingPathComponent(uri))
      }
      guard let bytes, let size = ImageSize.read(bytes) else { return Texture(name: name, width: 0, height: 0) }
      return Texture(name: name, width: size.0, height: size.1)
    }
  }
}

/// A node's 4×4 transform, column-major as glTF writes it.
nonisolated struct Matrix {
  var m: [Double]
  static let identity = Matrix(m: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])

  init(m: [Double]) { self.m = m }

  init(node: [String: Any]) {
    if let matrix = node["matrix"] as? [Double], matrix.count == 16 { m = matrix; return }
    let t = node["translation"] as? [Double] ?? [0, 0, 0]
    let r = node["rotation"] as? [Double] ?? [0, 0, 0, 1]
    let s = node["scale"] as? [Double] ?? [1, 1, 1]
    let (x, y, z, w) = (r[0], r[1], r[2], r[3])
    let rot = [1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w),
               2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w),
               2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)]
    m = [rot[0] * s[0], rot[1] * s[0], rot[2] * s[0], 0, rot[3] * s[1], rot[4] * s[1], rot[5] * s[1], 0,
         rot[6] * s[2], rot[7] * s[2], rot[8] * s[2], 0, t[0], t[1], t[2], 1]
  }

  static func * (a: Matrix, b: Matrix) -> Matrix {
    var out = [Double](repeating: 0, count: 16)
    for c in 0..<4 { for r in 0..<4 { out[c * 4 + r] = (0..<4).reduce(0) { $0 + a.m[$1 * 4 + r] * b.m[c * 4 + $1] } } }
    return Matrix(m: out)
  }

  func apply(_ p: SIMD3<Double>) -> SIMD3<Double> {
    SIMD3(m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12], m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13],
          m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14])
  }
}

/// Pixel sizes from PNG, JPEG and WebP headers.
nonisolated enum ImageSize {
  static func read(_ d: Data) -> (Int, Int)? {
    let b = [UInt8](d.prefix(64 * 1024))
    func be16(_ i: Int) -> Int { Int(b[i]) << 8 | Int(b[i + 1]) }
    func be32(_ i: Int) -> Int { be16(i) << 16 | be16(i + 2) }
    if b.count > 24, b[0] == 0x89, b[1] == 0x50 { return (be32(16), be32(20)) }
    if b.count > 30, b[0...3] == [0x52, 0x49, 0x46, 0x46], b[12...15] == [0x56, 0x50, 0x38, 0x4C] {
      let bits = Int(b[21]) | Int(b[22]) << 8 | Int(b[23]) << 16 | Int(b[24]) << 24
      return ((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1)
    }
    if b.count > 30, b[0...3] == [0x52, 0x49, 0x46, 0x46], b[12...15] == [0x56, 0x50, 0x38, 0x20] {
      return ((Int(b[26]) | Int(b[27]) << 8) & 0x3FFF, (Int(b[28]) | Int(b[29]) << 8) & 0x3FFF)
    }
    guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
    var i = 2
    while i + 9 < b.count {
      guard b[i] == 0xFF else { return nil }
      let marker = b[i + 1], length = be16(i + 2)
      if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) { return (be16(i + 7), be16(i + 5)) }
      i += 2 + length
    }
    return nil
  }
}
