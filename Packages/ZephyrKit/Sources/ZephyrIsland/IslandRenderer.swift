import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ZephyrKit

/// Draws a design as a PNG for agents and scripts to look at: relief shaded over land cover, water, the regions'
/// outlines, roads by class, junctions with their names, landmarks and the bridges' lines out to the climb islands.
nonisolated enum IslandRenderer {
  struct View {
    var minX: Double, maxX: Double, minY: Double, maxY: Double
    var width: Int
    var height: Int { max(1, Int(Double(width) * (maxY - minY) / (maxX - minX))) }
    var metresPerPixel: Double { (maxX - minX) / Double(width) }

    func pixel(_ x: Double, _ y: Double) -> CGPoint {
      // CoreGraphics' origin is bottom left, as the map's is.
      CGPoint(x: (x - minX) / metresPerPixel, y: (y - minY) / metresPerPixel)
    }
  }

  static func view(_ args: DesignJSON) throws -> View {
    let width = min(4000, max(64, Int(args["size"]?.number ?? 800)))
    let e = IslandTerrain.extent
    guard let center = args["center"]?.numbers, center.count == 2 else {
      return View(minX: e.minX, maxX: e.maxX, minY: e.minY, maxY: e.maxY, width: width)
    }
    let span = max(0.2, args["span"]?.number ?? 4) * 1000
    let aspect = (e.maxY - e.minY) / (e.maxX - e.minX)
    return View(minX: center[0] * 1000 - span / 2, maxX: center[0] * 1000 + span / 2,
                minY: center[1] * 1000 - span * aspect / 2, maxY: center[1] * 1000 + span * aspect / 2, width: width)
  }

  static func render(_ editor: IslandEditor, args: DesignJSON) throws -> (Data, DesignJSON) {
    let preview = try editor.preview()
    let view = try view(args)
    let w = view.width, h = view.height
    guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
      throw IslandEditor.EditError("couldn't make a \(w)×\(h) image")
    }
    ground(preview, view: view, into: context)
    overlay(preview, view: view, highlight: args["highlight"]?.string, into: context)
    guard let image = context.makeImage() else { throw IslandEditor.EditError("couldn't draw the image") }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
      throw IslandEditor.EditError("couldn't write a PNG")
    }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
    let info = DesignJSON.object([
      ("ok", .bool(true)), ("width", .number(Double(w))), ("height", .number(Double(h))),
      ("view", .numbers([view.minX / 1000, view.minY / 1000, view.maxX / 1000, view.maxY / 1000])),
      ("metresPerPixel", .number((view.metresPerPixel * 10).rounded() / 10)),
    ])
    return (data as Data, info)
  }

  // MARK: Ground

  typealias RGB = SIMD3<Double>

  static func biomeColor(_ biome: Biome) -> RGB {
    switch biome {
    case .meadow: RGB(0.56, 0.68, 0.34)
    case .polder: RGB(0.46, 0.66, 0.30)
    case .dunes: RGB(0.86, 0.80, 0.58)
    case .marsh: RGB(0.47, 0.55, 0.38)
    case .fields: RGB(0.62, 0.66, 0.36)
    case .heath: RGB(0.55, 0.47, 0.45)
    case .vineyard: RGB(0.62, 0.58, 0.36)
    case .forest: RGB(0.30, 0.46, 0.25)
    case .alpine: RGB(0.58, 0.62, 0.42)
    }
  }

  static func ground(_ p: IslandPreview, view: View, into context: CGContext) {
    let w = view.width, h = view.height, mpp = view.metresPerPixel
    guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return }
    let sea = RGB(0.20, 0.45, 0.62), shallow = RGB(0.36, 0.62, 0.72), water = RGB(0.26, 0.56, 0.72)
    let rock = RGB(0.55, 0.53, 0.50), snow = RGB(0.95, 0.96, 0.97), woods = RGB(0.22, 0.38, 0.20)
    let light = SIMD3<Double>(-0.6, 0.55, 0.6) / simd_length_(SIMD3<Double>(-0.6, 0.55, 0.6))
    let rows = (0..<h).map { $0 }
    let pixels = UnsafeMutablePointer<UInt8>(data)
    nonisolated(unsafe) let out = pixels
    DispatchQueue.concurrentPerform(iterations: rows.count) { row in
      // Row 0 of the buffer is the image's top.
      let y = view.maxY - (Double(row) + 0.5) * mpp
      for column in 0..<w {
        let x = view.minX + (Double(column) + 0.5) * mpp
        let g = p.ground(x: x, y: y)
        var c: RGB
        if let level = p.waterLevel(x: x, y: y), level >= g - 0.05, g > IslandTerrain.seaLevel - 0.5 {
          c = water
        } else if g < IslandTerrain.seaLevel {
          c = mix(shallow, sea, min(1, -g / 25))
        } else {
          let cover = p.cover(x: x, y: y)
          c = biomeColor(cover.biome)
          c = mix(c, woods, min(1, cover.forest) * 0.6)
          c = mix(c, rock, smooth(900, 1150, g) * 0.7)
          c = mix(c, snow, smooth(1200, 1350, g))
          let gx = p.ground(x: x + mpp, y: y) - g, gy = p.ground(x: x, y: y + mpp) - g
          let n = SIMD3(-gx / mpp, 1, -gy / mpp)
          let shade = max(0, (n * light).sum() / simd_length_(n))
          c *= 0.55 + 0.6 * shade
        }
        let k = (row * w + column) * 4
        out[k] = UInt8(max(0, min(255, c.x * 255)))
        out[k + 1] = UInt8(max(0, min(255, c.y * 255)))
        out[k + 2] = UInt8(max(0, min(255, c.z * 255)))
        out[k + 3] = 255
      }
    }
  }

  static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB { a + (b - a) * t }
  static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
  }
  static func simd_length_(_ v: SIMD3<Double>) -> Double { (v * v).sum().squareRoot() }

  // MARK: Overlay

  static func roadStyle(_ c: RoadClass) -> (CGColor, CGFloat) {
    switch c {
    case .boulevard: (CGColor(red: 0.25, green: 0.25, blue: 0.27, alpha: 1), 2.4)
    case .country, .polder: (CGColor(red: 0.35, green: 0.33, blue: 0.30, alpha: 1), 2)
    case .lane: (CGColor(red: 0.40, green: 0.30, blue: 0.18, alpha: 1), 1.4)
    case .pass: (CGColor(red: 0.55, green: 0.24, blue: 0.16, alpha: 1), 2)
    case .coast: (CGColor(red: 0.20, green: 0.30, blue: 0.45, alpha: 1), 2)
    case .dyke: (CGColor(red: 0.30, green: 0.45, blue: 0.22, alpha: 1), 1.6)
    }
  }

  static func overlay(_ p: IslandPreview, view: View, highlight: String?, into ctx: CGContext) {
    let scale = max(1, CGFloat(view.width) / 900)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    // Regions, faintly.
    ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.25))
    ctx.setLineWidth(0.8 * scale)
    ctx.setLineDash(phase: 0, lengths: [4 * scale, 3 * scale])
    for region in p.regions where region.points.count > 2 {
      ctx.addLines(between: region.points.map { view.pixel($0.x, $0.y) })
      ctx.closePath()
      ctx.strokePath()
    }
    ctx.setLineDash(phase: 0, lengths: [])
    // Bridges out to the climb islands.
    ctx.setStrokeColor(CGColor(red: 0.95, green: 0.95, blue: 0.92, alpha: 0.9))
    ctx.setLineWidth(1.6 * scale)
    for bridge in p.bridges {
      ctx.addLines(between: [view.pixel(bridge.from.x, bridge.from.y), view.pixel(bridge.to.x, bridge.to.y)])
      ctx.strokePath()
    }
    let route = highlight.flatMap { id in p.profile(route: id, step: Route.spacing) }
    for road in p.roads {
      let (color, width) = roadStyle(road.roadClass)
      let lit = road.name == highlight
      ctx.setStrokeColor(lit ? CGColor(red: 0.95, green: 0.35, blue: 0.1, alpha: 1) : color)
      // Zoomed in, roads take their own width.
      ctx.setLineWidth(max((lit ? width * 1.8 : width) * scale, CGFloat(road.halfWidth * 2 / view.metresPerPixel)))
      ctx.addLines(between: road.samples.map { view.pixel($0.x, $0.y) })
      ctx.strokePath()
      if view.metresPerPixel < 12 {
        // Its drawn corners, as handles.
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
        for c in p.corners(road: road.name) {
          let q = view.pixel(c.x, c.y)
          ctx.fillEllipse(in: CGRect(x: q.x - 2 * scale, y: q.y - 2 * scale, width: 4 * scale, height: 4 * scale))
        }
      }
    }
    if let route {
      ctx.setStrokeColor(CGColor(red: 0.95, green: 0.35, blue: 0.1, alpha: 1))
      ctx.setLineWidth(3.5 * scale)
      ctx.addLines(between: route.map { view.pixel($0.x, $0.y) })
      ctx.strokePath()
    }
    for mark in p.landmarks {
      let q = view.pixel(mark.x, mark.y), r = 3 * scale
      ctx.setFillColor(mark.kind == "boat" ? CGColor(red: 1, green: 1, blue: 1, alpha: 1) : CGColor(red: 0.75, green: 0.15, blue: 0.2, alpha: 1))
      ctx.fill(CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
      if view.metresPerPixel < 8 {
        label(mark.name, at: CGPoint(x: q.x + r + 2, y: q.y - r), size: 9 * scale, in: ctx,
              color: CGColor(red: 0.45, green: 0.05, blue: 0.1, alpha: 1))
      }
    }
    let towns = p.towns
    for j in p.junctions {
      let q = view.pixel(j.x, j.y), r = (towns[j.id] == nil ? 2.5 : 4) * scale
      ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
      ctx.fillEllipse(in: CGRect(x: q.x - r - 1, y: q.y - r - 1, width: 2 * r + 2, height: 2 * r + 2))
      ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1))
      ctx.fillEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
      label(j.name, at: CGPoint(x: q.x + r + 3, y: q.y + 2), size: 10 * scale, in: ctx, color: CGColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1))
    }
  }

  static func label(_ text: String, at point: CGPoint, size: CGFloat, in ctx: CGContext, color: CGColor) {
    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    let attributes: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    // A pale halo so names read over relief.
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 2.5, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
    ctx.textPosition = point
    CTLineDraw(line, ctx)
    ctx.restoreGState()
  }
}
