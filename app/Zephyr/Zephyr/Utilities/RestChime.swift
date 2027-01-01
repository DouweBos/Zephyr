// Utilities/RestChime.swift
// Zephyr
//
// The end of a rest between strength sets: a chime on the Mac, where nobody holds the device, a haptic on iPhone.

#if os(macOS)
import AppKit
#endif

@MainActor
enum RestChime {
    static func play() {
        #if os(macOS)
        NSSound(named: "Glass")?.play()
        #else
        Haptics.play(.success)
        #endif
    }
}
