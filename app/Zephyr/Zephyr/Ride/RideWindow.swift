// Ride/RideWindow.swift
// Zephyr
//
// The ride's window goes full screen with the ride, as Zwift runs, and comes back when it ends, undoing only what
// the ride did.

#if os(macOS)
import AppKit
import SwiftUI

@MainActor
enum RideWindow {
    private static weak var window: NSWindow?
    private static var entered = false
    private static var waiting: NSObjectProtocol?

    static var isFullScreen: Bool { window?.styleMask.contains(.fullScreen) ?? false }

    /// The ride screen is in `window`: full screen when the rider wants it (Settings, on unless turned off). macOS
    /// ignores full screen for a window in the background, as a ride opened at launch can be: it waits until it's key.
    static func rideStarted(in window: NSWindow) {
        self.window = window
        guard ZephyrPreferences.ridesFullScreen, !window.styleMask.contains(.fullScreen) else { return }
        guard window.isKeyWindow else {
            stopWaiting()
            waiting = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window,
                                                             queue: .main) { _ in
                MainActor.assumeIsolated {
                    stopWaiting()
                    rideStarted(in: window)
                }
            }
            return
        }
        entered = true
        window.toggleFullScreen(nil)
    }

    static func rideEnded() {
        stopWaiting()
        defer { window = nil }
        guard entered else { return }
        entered = false
        if let window, window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
    }

    static func toggle() {
        guard let window else { return }
        stopWaiting()
        entered = !window.styleMask.contains(.fullScreen)
        window.toggleFullScreen(nil)
    }

    private static func stopWaiting() {
        if let waiting { NotificationCenter.default.removeObserver(waiting) }
        waiting = nil
    }
}

/// Finds the window the ride screen lands in, once it's on screen: a ride opened at launch shows before its window does.
struct RideWindowReader: NSViewRepresentable {
    func makeNSView(context: Context) -> Reader { Reader() }
    func updateNSView(_ view: Reader, context: Context) {}

    final class Reader: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            Task { @MainActor in
                for _ in 0..<40 where !window.isVisible { try? await Task.sleep(for: .milliseconds(250)) }
                RideWindow.rideStarted(in: window)
            }
        }
    }
}
#endif
