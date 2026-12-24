// Utilities/Haptics.swift
// Zephyr
//
// iPhone haptics in one place; a no-op on the Mac.

#if os(iOS)
import UIKit
#endif

@MainActor
enum Haptics {
    enum Kind { case tap, success, warning, step }

    static func play(_ kind: Kind) {
        #if os(iOS)
        switch kind {
        case .tap: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .step: UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning: UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        #endif
    }
}
