// Components/RideMinimap+Course.swift
// Zephyr
//
// An event's furniture on the map, for the flat ride view: a race's pen between its barriers behind the start, and a
// line across the road under each arch with the arch's name beside it.

import SwiftUI
import ZephyrKit

extension RideMinimap {
    /// Drawn before the towns are named, so its labels keep their place and a town's name gives way.
    func drawCourse(_ course: EventCourseLayout, in context: inout GraphicsContext, frame: MinimapFrame, width: Double,
                    placed: inout [CGRect]) {
        if let pen = course.pen {
            var path = Path()
            let points = stride(from: pen.lowerBound, through: pen.upperBound, by: 2).map { d -> CGPoint in
                let p = route.position(at: d)
                return frame.point(p.x, p.y)
            }
            path.addLines(points)
            context.stroke(path, with: .color(Theme.World.signWhite.opacity(0.85)),
                           style: StrokeStyle(lineWidth: width + 8, lineCap: .butt))
            context.stroke(path, with: .color(Theme.accent), style: StrokeStyle(lineWidth: width, lineCap: .butt))
        }
        var shadowed = context
        shadowed.addFilter(.shadow(color: Theme.World.cover.opacity(0.9), radius: 1.5))
        for gate in course.gates {
            let here = route.position(at: gate.metres), p = frame.point(here.x, here.y)
            guard frame.contains(p, inset: -20) else { continue }
            // Across the road: the road runs (cos, sin) of its heading, so on a map whose y runs down its normal is (sin, cos).
            let half = max(7, width * 1.8), dx = sin(here.heading) * half, dy = cos(here.heading) * half
            var bar = Path()
            bar.move(to: CGPoint(x: p.x - dx, y: p.y - dy))
            bar.addLine(to: CGPoint(x: p.x + dx, y: p.y + dy))
            context.stroke(bar, with: .color(Theme.World.tyre), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            context.stroke(bar, with: .color(Theme.World.signWhite), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [3, 3]))
            let text = shadowed.resolve(Text(gate.arch.title.uppercased()).font(style.labelFont.weight(.heavy))
                .foregroundStyle(Theme.World.signWhite))
            let size = text.measure(in: CGSize(width: 240, height: 40))
            let rect = CGRect(x: p.x + half + 4, y: p.y - size.height - 2, width: size.width, height: size.height)
            placed.append(rect)
            shadowed.draw(text, in: rect)
        }
    }
}
