// Ride/World/EventCourse.swift
// Zephyr
//
// An event's furniture on the road, for Zephyr World: the inflatable arch over the start and the finish (one arch
// where a loop race starts and finishes in the same place), the lines painted under them, and the pen's barriers along
// both verges behind the start. Each piece faces the way the race is ridden, +z to the rider's right.

import Foundation
import simd
import ZephyrKit

nonisolated struct EventCourse: Equatable, Sendable {
    enum Piece: UInt8, Sendable {
        case start, finish, startFinish
        /// One crowd barrier, its sponsor panel facing the road (+z).
        case barrier
    }

    struct Placed: Equatable, Sendable {
        var piece: Piece
        /// The road's half-width there, which the arch spans.
        var halfWidth: Float
        var transform: simd_float4x4
    }

    let name: String
    var placed: [Placed]

    /// One barrier's length; the pen runs this far behind the start beyond the field's rows.
    static let barrierM = 2.5
    static let penSlackM = 6.0
    /// A finish this close to the start, round a loop, shares its arch.
    static let sharedArchM = 25.0

    init(name: String, placed: [Placed]) {
        self.name = name
        self.placed = placed
    }

    init(run: EventRun, route: Route, riders: Int) {
        name = run.name
        var placed: [Placed] = []
        let lap = route.lengthM
        let apart = lap > 0 && route.isLoop
            ? abs(remainder(run.finishM - run.startM, lap)) : abs(run.finishM - run.startM)
        if apart < Self.sharedArchM {
            placed.append(Self.place(.startFinish, route: route, at: run.finishM))
        } else {
            placed.append(Self.place(.start, route: route, at: run.startM))
            placed.append(Self.place(.finish, route: route, at: run.finishM))
        }
        if run.isRace {
            let rows = Double(riders / 3 + 1)
            let depth = rows * GroupRide.penRowM + Self.penSlackM
            for back in stride(from: Self.barrierM / 2, to: depth, by: Self.barrierM) {
                for side in [-1.0, 1.0] {
                    if let barrier = Self.barrier(route: route, at: run.startM - back, side: side) { placed.append(barrier) }
                }
            }
        }
        self.placed = placed
    }

    static func place(_ piece: Piece, route: Route, at metres: Double) -> Placed {
        let here = route.position(at: metres)
        return Placed(piece: piece, halfWidth: Float(route.halfWidth(at: metres)),
                      transform: Scenery.place(here.x, here.y, here.elevationM, turn: Float(here.heading), scale: 1))
    }

    /// A barrier at the verge on `side` (+1 the rider's right), turned so its panel faces the road; none on the inside
    /// of a corner, where it would stand in the road round the bend.
    static func barrier(route: Route, at metres: Double, side: Double) -> Placed? {
        let here = route.position(at: metres)
        let out = route.halfWidth(at: metres) + 0.4
        let x = here.x + sin(here.heading) * out * side, y = here.y - cos(here.heading) * out * side
        for near in stride(from: metres - 12, through: metres + 12, by: 1) {
            let road = route.position(at: near)
            guard hypot(x - road.x, y - road.y) >= route.halfWidth(at: near) + 0.2 else { return nil }
        }
        let turn = Float(here.heading + (side > 0 ? .pi : 0))
        return Placed(piece: .barrier, halfWidth: Float(route.halfWidth(at: metres)),
                      transform: Scenery.place(x, y, here.elevationM, turn: turn, scale: 1))
    }
}
