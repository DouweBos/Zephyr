// Renders Zephyr's app icon into app/Zephyr/Zephyr/AppIcon.icon (Icon Composer bundle).
// Usage: swift scripts/render-icon.swift [output .icon path]
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct Appearance {
    let name: String
    let background: (top: String, bottom: String)
    let glyph: String
}

let light = Appearance(name: "light", background: ("#2BC7BA", "#08706B"), glyph: "#FFFFFF")
let dark = Appearance(name: "dark", background: ("#0D3B39", "#06201E"), glyph: "#3FCFC4")
let gradientAngle: CGFloat = 20 // degrees off vertical, top-left → bottom-right

// MARK: - Glyph (designed on the 1024 macOS grid, y down, body at 100...924)

func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

/// One gust: a line that sweeps right and curls back on itself at the end.
func gust(y: CGFloat, from x0: CGFloat, to x1: CGFloat, curl r: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: point(x0, y))
    p.addLine(to: point(x1, y))
    p.addArc(center: point(x1, y - r), radius: r, startAngle: .pi / 2, endAngle: -.pi * 0.95, clockwise: true)
    return p
}

/// Three gusts of the west wind, stroked with round ends.
func glyph() -> CGPath {
    let lines = CGMutablePath()
    lines.addPath(gust(y: 410, from: 250, to: 640, curl: 78))
    lines.addPath(gust(y: 545, from: 300, to: 760, curl: 0.001))
    // The lower gust curls down: the upper shape mirrored about its own line.
    let mirror = CGAffineTransform(translationX: 0, y: 2 * 680).scaledBy(x: 1, y: -1)
    lines.addPath(gust(y: 680, from: 230, to: 580, curl: 70), transform: mirror)
    return lines.copy(strokingWithWidth: 62, lineCap: .round, lineJoin: .round, miterLimit: 10)
}

// MARK: - Output

func rgb(_ hex: String) -> [CGFloat] {
    var v: UInt64 = 0
    Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v)
    return [CGFloat((v >> 16) & 0xFF) / 255, CGFloat((v >> 8) & 0xFF) / 255, CGFloat(v & 0xFF) / 255]
}

func color(_ hex: String) -> CGColor {
    let c = rgb(hex)
    return CGColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)
}

/// Icon Composer's canvas is the icon body, so the 824 grid body is scaled up to fill 1024.
func writeGlyph(_ appearance: Appearance, to url: URL) throws {
    let size = 1024
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale: CGFloat = 1024 / 824
    ctx.translateBy(x: 512, y: 512)
    ctx.scaleBy(x: scale, y: -scale)
    ctx.translateBy(x: -512, y: -512)
    ctx.addPath(glyph())
    ctx.setFillColor(color(appearance.glyph))
    ctx.fillPath()

    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
}

func srgbString(_ hex: String) -> String {
    "srgb:" + (rgb(hex) + [1]).map { String(format: "%.5f", $0) }.joined(separator: ",")
}

func fill(_ appearance: Appearance) -> [String: Any] {
    let dx = 0.5 * sin(gradientAngle * .pi / 180)
    // Decimal keeps the JSON free of float noise.
    func coord(_ v: CGFloat) -> NSDecimalNumber { NSDecimalNumber(string: String(format: "%.3f", v)) }
    return ["linear-gradient": [srgbString(appearance.background.top), srgbString(appearance.background.bottom)],
            "orientation": ["start": ["x": coord(0.5 - dx), "y": 0], "stop": ["x": coord(0.5 + dx), "y": 1]]]
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let bundle = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : root.appendingPathComponent("app/Zephyr/Zephyr/AppIcon.icon")
let assets = bundle.appendingPathComponent("Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

for appearance in [light, dark] {
    try writeGlyph(appearance, to: assets.appendingPathComponent("glyph-\(appearance.name).png"))
}

let icon: [String: Any] = [
    "fill-specializations": [["value": fill(light)], ["appearance": "dark", "value": fill(dark)]],
    "groups": [[
        "layers": [[
            "name": "glyph",
            "glass": false,
            "image-name-specializations": [["value": "glyph-light.png"], ["appearance": "dark", "value": "glyph-dark.png"]],
        ]],
        "shadow": ["kind": "neutral", "opacity": 0.5],
        "specular": false,
        "translucency": ["enabled": false, "value": 0.5],
    ]],
    "supported-platforms": ["squares": "shared"],
]
let json = try JSONSerialization.data(withJSONObject: icon, options: [.prettyPrinted, .sortedKeys])
try json.write(to: bundle.appendingPathComponent("icon.json"))
print("Wrote \(bundle.path)")
