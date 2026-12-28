// Utilities/ScreenAwake.swift
// Zephyr
//
// Keeps the iPhone's screen on while a view needs it (the companion on the bars); a no-op on the Mac.

import SwiftUI
#if os(iOS)
import UIKit
#endif

private struct ScreenAwake: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: isOn, initial: true) { _, on in Self.set(on) }
            .onDisappear { Self.set(false) }
    }

    @MainActor private static func set(_ on: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = on
        #endif
    }
}

extension View {
    func keepsScreenAwake(_ isOn: Bool) -> some View { modifier(ScreenAwake(isOn: isOn)) }
}
