// A window drawing a WorldLink recording through the engine's C interface, as Zephyr's ride view will:
//     apple/demo.sh <recording.zwl[.gz]> [seconds]
import AppKit
import QuartzCore
import RideEngineC

final class EngineView: NSView {
    let metal = CAMetalLayer()
    var engine: OpaquePointer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = metal
        metal.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    }

    required init?(coder: NSCoder) { nil }

    var pixels: (UInt32, UInt32) {
        let scale = metal.contentsScale
        return (UInt32(bounds.width * scale), UInt32(bounds.height * scale))
    }

    func start(_ recording: Data) {
        let (w, h) = pixels
        engine = ride_engine_create(Unmanaged.passUnretained(metal).toOpaque(), w, h)
        guard let engine else { fatalError("no engine") }
        recording.withUnsafeBytes { ride_engine_feed(engine, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        print("tiles", ride_engine_tile_count(engine))
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        if let engine { let (w, h) = pixels; ride_engine_resize(engine, w, h) }
    }
}

func gunzip(_ url: URL) -> Data {
    guard url.pathExtension == "gz" else { return try! Data(contentsOf: url) }
    let out = FileManager.default.temporaryDirectory.appendingPathComponent("ride-demo.zwl")
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "gunzip -c '\(url.path)' > '\(out.path)'"]
    try! p.run()
    p.waitUntilExit()
    return try! Data(contentsOf: out)
}

let args = CommandLine.arguments
let recording = gunzip(URL(fileURLWithPath: args[1]))
let seconds = args.count > 2 ? Double(args[2])! : 5

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 1280, height: 720),
                      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
window.title = "Ride engine"
let view = EngineView(frame: window.contentLayoutRect)
window.contentView = view
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
view.start(recording)

var frames = 0, failures = 0
let started = Date()
var previous = Date()
Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
    let now = Date()
    let interval = Float(now.timeIntervalSince(previous) * 1000)
    previous = now
    if ride_engine_render(view.engine, interval) == 0 { frames += 1 } else { failures += 1 }
    if Date().timeIntervalSince(started) > seconds {
        timer.invalidate()
        print("frames \(frames), skipped \(failures), window \(window.windowNumber)")
        if let path = ProcessInfo.processInfo.environment["RIDE_DEMO_SHOT"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l\(window.windowNumber)", path]
            try? p.run()
            p.waitUntilExit()
        }
        app.terminate(nil)
    }
}
app.run()
