// Views/WideColumns.swift
// Zephyr
//
// Two columns on a wide iPad or Mac window: a list and its detail beside it, as Plan and Library lay out at regular
// width. The Mac reports no size class, so its window's width alone decides, resizing down to the single column.

import SwiftUI
import ZephyrKit

/// Whether a screen has the room for a second column: not compact (the Mac has no size class) and at least `minWidth`
/// points across.
struct WideColumnsReader<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    var minWidth: CGFloat = 900
    @ViewBuilder let content: (Bool) -> Content
    @State private var width: CGFloat = 0

    var body: some View {
        content(WideColumns.fits(sizeClass: sizeClass, width: width, minWidth: minWidth))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

enum WideColumns {
    /// The list's column; the detail takes the rest.
    static let listWidth: CGFloat = 440

    static func fits(regular: Bool, width: CGFloat, minWidth: CGFloat = 900) -> Bool { regular && width >= minWidth }

    /// The Mac's nil size class counts as regular: its window's width decides.
    static func fits(sizeClass: UserInterfaceSizeClass?, width: CGFloat, minWidth: CGFloat = 900) -> Bool {
        fits(regular: sizeClass != .compact, width: width, minWidth: minWidth)
    }

    /// The session beside Plan's weeks: the one opened, else the next still planned from today, else the first.
    static func planDetail(open: String?, weeks: [TrainingWeek], now: Date) -> String? {
        if let open { return open }
        let sessions = weeks.flatMap(\.sessions).sorted { $0.date < $1.date }
        let today = Calendar.training.startOfDay(for: now)
        return sessions.first { $0.status == .planned && $0.date >= today }?.id ?? sessions.first?.id
    }
}

extension View {
    /// The list's column: its width, the detail's divider after it.
    func wideListColumn() -> some View {
        frame(width: WideColumns.listWidth).frame(maxHeight: .infinity)
    }
}
