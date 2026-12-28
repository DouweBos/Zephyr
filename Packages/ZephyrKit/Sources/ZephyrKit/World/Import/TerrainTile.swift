import Foundation

/// Deflate through Foundation, which reads raw streams: gzip and zlib wrappers are peeled off first.
nonisolated enum Inflate {
  enum Failure: LocalizedError {
    case corrupt
    var errorDescription: String? { "A downloaded map tile was damaged." }
  }

  static func raw(_ data: Data) throws -> Data {
    do { return try (data as NSData).decompressed(using: .zlib) as Data } catch { throw Failure.corrupt }
  }

  /// A zlib stream: a two-byte header, deflate, then a four-byte checksum.
  static func zlib(_ data: Data) throws -> Data {
    guard data.count > 6 else { throw Failure.corrupt }
    return try raw(data.subdata(in: data.startIndex + 2..<data.endIndex - 4))
  }

  static func gunzipIfNeeded(_ data: Data) throws -> Data {
    let b = [UInt8](data.prefix(10))
    guard b.count == 10, b[0] == 0x1F, b[1] == 0x8B else { return data }
    let bytes = [UInt8](data), flags = b[3]
    var i = 10
    if flags & 4 != 0, bytes.count > i + 2 { i += 2 + Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
    if flags & 8 != 0 { while i < bytes.count, bytes[i] != 0 { i += 1 }; i += 1 }
    if flags & 16 != 0 { while i < bytes.count, bytes[i] != 0 { i += 1 }; i += 1 }
    if flags & 2 != 0 { i += 2 }
    guard i < bytes.count - 8 else { throw Failure.corrupt }
    return try raw(Data(bytes[i..<(bytes.count - 8)]))
  }
}

/// An elevation tile in the Terrarium encoding (AWS Terrain Tiles): a 256 px PNG whose colour is the height,
/// `red × 256 + green + blue / 256 − 32768` metres.
nonisolated public struct TerrainTile: Sendable {
  public let tile: MapTile
  public let size: Int
  let heights: [Float]

  public init(_ tile: MapTile, png: Data) throws {
    let image = try PNGImage(png)
    guard image.width == image.height, image.channels >= 3 else { throw Inflate.Failure.corrupt }
    self.tile = tile
    size = image.width
    var heights = [Float](repeating: 0, count: size * size)
    for k in 0..<size * size {
      let p = k * image.channels
      heights[k] = Float(image.pixels[p]) * 256 + Float(image.pixels[p + 1]) + Float(image.pixels[p + 2]) / 256 - 32768
    }
    self.heights = heights
  }

  /// Height at a point inside the tile, bilinear between pixel centres; nil off the tile.
  public func height(lat: Double, lon: Double) -> Double? {
    let uv = tile.uv(lat: lat, lon: lon)
    guard (0...1).contains(uv.u), (0...1).contains(uv.v) else { return nil }
    let fx = min(Double(size - 1), max(0, uv.u * Double(size) - 0.5))
    let fy = min(Double(size - 1), max(0, uv.v * Double(size) - 0.5))
    let i = min(size - 2, Int(fx)), j = min(size - 2, Int(fy))
    let tx = Float(fx - Double(i)), ty = Float(fy - Double(j))
    let a = heights[j * size + i], b = heights[j * size + i + 1]
    let c = heights[(j + 1) * size + i], d = heights[(j + 1) * size + i + 1]
    return Double((a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty)
  }
}

/// An 8-bit, non-interlaced greyscale, RGB or RGBA PNG, decoded without ImageIO so the engine stays platform-free.
nonisolated struct PNGImage {
  let width: Int, height: Int, channels: Int
  let pixels: [UInt8]

  init(_ data: Data) throws {
    let bytes = [UInt8](data)
    guard bytes.count > 33, bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else { throw Inflate.Failure.corrupt }
    func u32(_ i: Int) -> Int { Int(bytes[i]) << 24 | Int(bytes[i + 1]) << 16 | Int(bytes[i + 2]) << 8 | Int(bytes[i + 3]) }
    var i = 8, idat = Data(), w = 0, h = 0, colour = 0
    while i + 8 <= bytes.count {
      let length = u32(i), type = String(decoding: bytes[i + 4..<i + 8], as: UTF8.self), body = i + 8
      guard body + length <= bytes.count else { throw Inflate.Failure.corrupt }
      switch type {
      case "IHDR":
        w = u32(body)
        h = u32(body + 4)
        colour = Int(bytes[body + 9])
        guard bytes[body + 8] == 8, bytes[body + 12] == 0 else { throw Inflate.Failure.corrupt }
      case "IDAT": idat.append(contentsOf: bytes[body..<body + length])
      default: break
      }
      if type == "IEND" { break }
      i = body + length + 4
    }
    let channels = switch colour {
    case 0: 1
    case 2: 3
    case 4: 2
    case 6: 4
    default: 0
    }
    guard w > 0, h > 0, channels > 0 else { throw Inflate.Failure.corrupt }
    let raw = [UInt8](try Inflate.zlib(idat)), stride = w * channels
    guard raw.count >= h * (stride + 1) else { throw Inflate.Failure.corrupt }
    var out = [UInt8](repeating: 0, count: h * stride)
    for row in 0..<h {
      let filter = raw[row * (stride + 1)], src = row * (stride + 1) + 1, dst = row * stride
      for k in 0..<stride {
        let x = Int(raw[src + k])
        let a = k >= channels ? Int(out[dst + k - channels]) : 0
        let b = row > 0 ? Int(out[dst - stride + k]) : 0
        let c = row > 0 && k >= channels ? Int(out[dst - stride + k - channels]) : 0
        let value: Int = switch filter {
        case 1: x + a
        case 2: x + b
        case 3: x + (a + b) / 2
        case 4: x + Self.paeth(a, b, c)
        default: x
        }
        out[dst + k] = UInt8(truncatingIfNeeded: value)
      }
    }
    width = w
    height = h
    self.channels = channels
    pixels = out
  }

  static func paeth(_ a: Int, _ b: Int, _ c: Int) -> Int {
    let p = a + b - c, pa = abs(p - a), pb = abs(p - b), pc = abs(p - c)
    return pa <= pb && pa <= pc ? a : (pb <= pc ? b : c)
  }
}
