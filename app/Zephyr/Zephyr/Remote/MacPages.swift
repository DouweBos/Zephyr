// Remote/MacPages.swift
// Zephyr
//
// The Edge's Mac pages, ported from Freewheel: Zwift keyboard shortcuts, music, and the Apple TV.

#if os(macOS)
import Foundation
import ZephyrKit

/// Sends keyboard shortcuts to Zwift on this Mac. Needs Accessibility and Automation (System Events).
@MainActor
final class ZwiftPage: RemotePage {
    let title = "Zwift"
    let columns = 3
    private var camera = 1

    // macOS virtual key codes.
    private static let keys: [String: Int] = [
        "left": 123, "right": 124, "uturn": 125, "powerup": 49, "skip": 48, "bias_up": 116, "bias_down": 121
    ]

    func buttons() -> [RemoteButton] {
        [
            RemoteButton("left", "Left"), RemoteButton("uturn", "U-turn"), RemoteButton("right", "Right"),
            RemoteButton("powerup", "Power-up"), RemoteButton("camera", "Cam \(camera)"), RemoteButton("skip", "Skip blk"),
            RemoteButton("bias_down", "Bias -"), RemoteButton("bias_up", "Bias +")
        ]
    }

    func status() async -> String { "" }

    func perform(_ buttonID: String) async {
        if buttonID == "camera" {
            camera = camera % 9 + 1
            await send("keystroke \"\(camera)\"")
        } else if let code = Self.keys[buttonID] {
            await send("key code \(code)")
        }
    }

    private func send(_ action: String) async {
        _ = await Scripting.osascript("""
        tell application "System Events"
          set frontmost of (first process whose name contains "Zwift") to true
          \(action)
        end tell
        """)
    }
}

/// Spotify when it's running, otherwise Apple Music; volume is the Mac's.
@MainActor
final class MusicPage: RemotePage {
    let title = "Music"
    let columns = 3
    private var playing = false

    func buttons() -> [RemoteButton] {
        [
            RemoteButton("previous track", "Prev"), RemoteButton("playpause", playing ? "Pause" : "Play"),
            RemoteButton("next track", "Next"), RemoteButton("vol_down", "Vol -"), RemoteButton("vol_up", "Vol +")
        ]
    }

    func perform(_ buttonID: String) async {
        if buttonID == "vol_up" || buttonID == "vol_down" {
            let delta = buttonID == "vol_up" ? 10 : -10
            _ = await Scripting.osascript("set volume output volume ((output volume of (get volume settings)) + \(delta))")
        } else {
            _ = await Scripting.osascript("tell application \"\(await player())\" to \(buttonID)")
        }
    }

    func status() async -> String {
        let app = await player()
        let state = await Scripting.osascript(
            "if application \"\(app)\" is running then tell application \"\(app)\" to player state as string")
        playing = state == "playing"
        guard state == "playing" || state == "paused" else { return "\(app): stopped" }
        return await Scripting.osascript(
            "tell application \"\(app)\" to (name of current track) & linefeed & (artist of current track)")
    }

    private func player() async -> String {
        await Scripting.osascript("application \"Spotify\" is running") == "true" ? "Spotify" : "Music"
    }
}

/// The Apple TV through pyatv's `atvremote`, paired once from Terminal.
@MainActor
final class AppleTVPage: RemotePage {
    let title = "Apple TV"
    let columns = 3

    static let nameKey = "ZephyrAppleTVName"
    /// Set on the Edge Remote screen; atvremote addresses the Apple TV by name.
    private var name: String? { UserDefaults.standard.string(forKey: Self.nameKey).flatMap { $0.isEmpty ? nil : $0 } }

    func buttons() -> [RemoteButton] {
        [
            RemoteButton("menu", "Back"), RemoteButton("up", "Up"), RemoteButton("home", "Home"),
            RemoteButton("left", "Left"), RemoteButton("select", "OK"), RemoteButton("right", "Right"),
            RemoteButton("skip_backward", "-10s"), RemoteButton("down", "Down"), RemoteButton("play_pause", "Play")
        ]
    }

    func perform(_ buttonID: String) async {
        _ = await atvremote([buttonID])
    }

    func status() async -> String {
        guard Scripting.find("atvremote") != nil else { return "Install pyatv\n(see Edge Remote)" }
        guard name != nil else { return "Name your Apple TV\nin Edge Remote" }
        let output = await atvremote(["playing"])
        guard !output.isEmpty else { return "Not connected" }
        let fields = Dictionary(output.split(separator: "\n").compactMap { line -> (String, String)? in
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }, uniquingKeysWith: { first, _ in first })
        if fields["Device state"] == "Idle" { return "Idle" }
        return [fields["Title"], fields["Artist"] ?? fields["Series Name"]].compactMap { $0 }.joined(separator: "\n")
    }

    private func atvremote(_ commands: [String]) async -> String {
        guard let tool = Scripting.find("atvremote"), let name else { return "" }
        return await Scripting.run(tool, ["-n", name] + commands)
    }
}
#endif
