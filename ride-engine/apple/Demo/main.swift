// A window drawing a WorldLink recording through the engine's C interface, as Zephyr's ride view will:
//     apple/demo.sh <recording.zwl[.gz]> [seconds] [route.json]
// With a route it rides it from 3 km on manual power, then hands over to a stand-in trainer's bytes half way.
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
let route = args.count > 3 ? try! Data(contentsOf: URL(fileURLWithPath: args[3])) : nil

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
if let route, let engine = view.engine {
    var options = RideEngineOptions(start_m: 3000, ftp: 250, kg: 72, threshold_hr: 170,
                                    day: Int64(Date().timeIntervalSinceReferenceDate / 86400), unix: Date().timeIntervalSince1970)
    let started = route.withUnsafeBytes { ride_engine_start_ride(engine, $0.bindMemory(to: UInt8.self).baseAddress, $0.count, &options) }
    guard started == 0 else { fatalError(String(cString: ride_engine_last_error(engine))) }
    ride_engine_set_power(engine, 260, 90)
}

/// What CoreBluetooth would carry: the link's writes out, and a trainer granting control and reading 280 W back.
func standInTrainer(_ engine: OpaquePointer) {
    ride_engine_clear_power(engine)
    let characteristics: [UInt16] = [0x2AD2, 0x2AD9]
    ride_engine_ble_connected(engine, UInt8(RIDE_ENGINE_TRAINER), "Stand-in trainer", characteristics, characteristics.count)
    var write = RideEngineWrite()
    while ride_engine_ble_next_write(engine, &write) == 1 {
        let bytes = withUnsafeBytes(of: write.bytes) { Array($0.prefix(Int(write.length))) }
        print(String(format: "write %04X", write.characteristic), bytes)
        if bytes.first == 0x00 { ride_engine_ble_notify(engine, UInt8(RIDE_ENGINE_TRAINER), 0x2AD9, [0x80, 0x00, 0x01], 3) }
    }
}

func indoorBikeData(_ engine: OpaquePointer) {
    // Cadence and power present: 88 rpm, 280 W.
    let data: [UInt8] = [0x44, 0x00, 0x10, 0x0E, 176, 0, 0x18, 0x01]
    ride_engine_ble_notify(engine, UInt8(RIDE_ENGINE_TRAINER), 0x2AD2, data, data.count)
}

var frames = 0, failures = 0, handedOver = false
let started = Date()
var previous = Date()
Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
    let now = Date()
    let interval = Float(now.timeIntervalSince(previous) * 1000)
    previous = now
    if route != nil, let engine = view.engine {
        if !handedOver, now.timeIntervalSince(started) > seconds / 2 { handedOver = true; standInTrainer(engine) }
        if handedOver { indoorBikeData(engine) }
        ride_engine_advance(engine, interval / 1000)
        var write = RideEngineWrite()
        while ride_engine_ble_next_write(engine, &write) == 1 {}
    }
    if ride_engine_render(view.engine, interval) == 0 { frames += 1 } else { failures += 1 }
    if Date().timeIntervalSince(started) > seconds {
        timer.invalidate()
        print("frames \(frames), skipped \(failures), window \(window.windowNumber)")
        var state = RideEngineState()
        if ride_engine_ride_state(view.engine, &state) == 0 {
            print(String(format: "rode %.0f m in %.0f s at %.1f km/h on %.0f W, %d riders", state.distance_m, state.elapsed_s,
                         state.speed_kph, state.power_w, state.riders))
        }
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
