// Ride/RustWorld/WorldRenderer.swift
// Zephyr
//
// What the ride's world view needs of a renderer: the Rust ride engine in Zephyr's process, or Zephyr World (Godot)
// in its own while it's still there to fall back on.

#if os(macOS)
import Foundation

@MainActor
protocol WorldRenderer: AnyObject {
    var phase: ZephyrWorld.Phase { get }
    /// Whether frames and gallery stills can be asked for.
    var isConnected: Bool { get }
    var load: WorldLoad { get }
    var onSnapped: (UInt32, Bool) -> Void { get set }
    func start()
    func stop()
    func feed(_ scene: WorldScene, x: Double, y: Double)
    func snap(_ id: UInt32, camera: WorldLink.StillCamera, to file: URL)
    func resize(width: Double, height: Double, scale: Double)
}

extension ZephyrWorld: WorldRenderer {}

enum WorldRenderers {
    /// The ride engine, unless `-ZephyrRenderer godot` asks for Zephyr World.
    static func make() -> any WorldRenderer {
        LaunchOptions.rendersWithGodot ? ZephyrWorld() : RustWorld()
    }

    static var isAvailable: Bool {
        LaunchOptions.rendersWithGodot ? ZephyrWorld.isAvailable : RustWorld.isAvailable
    }
}
#endif
