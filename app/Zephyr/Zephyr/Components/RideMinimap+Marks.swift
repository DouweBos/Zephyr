// Components/RideMinimap+Marks.swift
// Zephyr
//
// The companion's map names what's coming: each segment ahead at its start in its colour, and each climb's length and
// gradient at its foot, placed nearest the rider first and never over another label.

import SwiftUI
import ZephyrKit

extension RideMinimap {
    /// A label on the map: its text, the point it names and its colour.
    struct Mark {
        let text: String, x: Double, y: Double, color: Color, metresAhead: Double
    }

    /// The segments and climbs starting ahead on this lap, nearest first.
    var upcomingMarks: [Mark] {
        let lap = route.wrap(distance)
        func ahead(_ startM: Double) -> Double? {
            let gap = startM - lap
            if gap >= -50 { return gap }
            return route.isLoop ? gap + route.lengthM : nil
        }
        let segments = route.segments.compactMap { segment -> Mark? in
            guard let gap = ahead(segment.startM) else { return nil }
            let p = route.position(at: segment.startM)
            return Mark(text: segment.segment.name, x: p.x, y: p.y, color: segment.segment.kind.color, metresAhead: gap)
        }
        // A climb timed as a segment is already named by it.
        let climbs = route.climbs.compactMap { climb -> Mark? in
            guard let gap = ahead(climb.startM),
                  !route.segments.contains(where: { $0.segment.kind == .climb && abs($0.startM - climb.startM) < 300 }) else { return nil }
            let p = route.position(at: climb.startM)
            return Mark(text: "\(Format.km(climb.lengthM)) at \(Int((climb.averageGrade * 100).rounded()))%", x: p.x, y: p.y,
                        color: Theme.warning, metresAhead: gap)
        }
        return (segments + climbs).sorted { $0.metresAhead < $1.metresAhead }
    }

    func labelMarks(in context: inout GraphicsContext, frame: MinimapFrame, placed: inout [CGRect]) {
        var shadowed = context
        shadowed.addFilter(.shadow(color: Theme.World.cover.opacity(0.9), radius: 1.5))
        for mark in upcomingMarks {
            let p = frame.point(mark.x, mark.y)
            guard frame.contains(p, inset: 4) else { continue }
            let text = shadowed.resolve(Text(mark.text).font(style.labelFont.weight(.bold)).foregroundStyle(mark.color))
            let size = text.measure(in: CGSize(width: 320, height: 60))
            let rect = CGRect(x: p.x + 7, y: p.y - size.height / 2, width: size.width, height: size.height)
            guard frame.contains(CGPoint(x: rect.maxX, y: rect.minY)), frame.contains(CGPoint(x: rect.maxX, y: rect.maxY)),
                  !placed.contains(where: { $0.insetBy(dx: -3, dy: -1).intersects(rect) }) else { continue }
            placed.append(rect)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(Theme.World.tyre))
            context.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(mark.color))
            shadowed.draw(text, in: rect)
        }
    }
}
