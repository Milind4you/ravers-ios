//
//  TourPath.swift
//  Where Rave Bunny and its bubble go in the app tour (Android TourPath.kt). Plain sums, so they can be tested.
//

import CoreGraphics

/// Where the bunny stands: the middle of its feet and its height.
struct TourStance: Equatable {
    var x: CGFloat
    var feet: CGFloat
    var height: CGFloat
}

/// One stretch of the way.
struct TourLeg: Equatable {
    enum Kind { case walk, climb, drop }
    let kind: Kind
    let from: CGPoint
    let to: CGPoint

    var way: CGFloat { hypot(to.x - from.x, to.y - from.y) }
    var seconds: Double {
        switch kind {
        case .walk: min(max(way / 230, 0.35), 1.3)
        case .climb: min(max(way / 420, 0.45), 1.2)
        case .drop: min(0.5 + way / 1500, 0.9)
        }
    }
}

enum TourPath {
    /// Up: walk along, then climb. Down: hop off, then walk along.
    static func legs(from: TourStance, to: TourStance) -> [TourLeg] {
        let a = CGPoint(x: from.x, y: from.feet), b = CGPoint(x: to.x, y: to.feet)
        let across = abs(b.x - a.x) > 12, up = a.y - b.y
        if abs(up) <= 24 { return across || abs(up) > 1 ? [TourLeg(kind: .walk, from: a, to: b)] : [] }
        let corner = up > 0 ? CGPoint(x: b.x, y: a.y) : CGPoint(x: a.x, y: b.y)
        if !across { return [TourLeg(kind: up > 0 ? .climb : .drop, from: a, to: b)] }
        return up > 0 ? [TourLeg(kind: .walk, from: a, to: corner), TourLeg(kind: .climb, from: corner, to: b)]
                      : [TourLeg(kind: .drop, from: a, to: corner), TourLeg(kind: .walk, from: corner, to: b)]
    }

    static func seconds(_ legs: [TourLeg]) -> Double { legs.reduce(0) { $0 + $1.seconds } }

    /// The leg at a moment, and how far along it is (0 to 1). Nil once the way is over.
    static func at(_ time: Double, _ legs: [TourLeg]) -> (leg: TourLeg, part: Double)? {
        var left = max(time, 0)
        for leg in legs {
            if left < leg.seconds { return (leg, left / leg.seconds) }
            left -= leg.seconds
        }
        return nil
    }
}

/// How far off the ground a hop is, 0 to 1. It crouches first and settles after it has landed.
func tourHopRise(_ t: Double) -> Double {
    let air = min(max((t - 0.2) / 0.6, 0), 1)
    return 4 * air * (1 - air)
}

/// How far along the way a hop is, 0 to 1. The feet stay put while it crouches and settles.
func tourHopTravel(_ t: Double) -> Double {
    let air = min(max((t - 0.2) / 0.6, 0), 1)
    return air * air * (3 - 2 * air)
}

/// The bunny next to the lit button and the bubble next to the bunny.
struct TourPlan: Equatable {
    enum Points { case up, down, nowhere }
    /// The side of the bubble its tail is on, and where along that side.
    enum Tail: Equatable { case top(CGFloat), bottom(CGFloat), leading(CGFloat), trailing(CGFloat) }

    var stand: TourStance
    var bubble: CGRect
    var tail: Tail
    var points: Points

    static let margin: CGFloat = 16
    static let gap: CGFloat = 10
    /// Room for the bubble's tail.
    static let tail: CGFloat = 12

    /// Half the bunny's width without the empty edge of its picture.
    static func half(_ height: CGFloat) -> CGFloat { height * 0.34 }
    /// The bubble always leaves room for the bunny beside it.
    static func bubbleWidth(_ screen: CGSize, _ height: CGFloat) -> CGFloat {
        min(280, screen.width - margin * 2 - half(height) * 2 - tail)
    }

    /// `beside` puts the bubble next to the bunny, so the page under it stays in view.
    static func make(target: CGRect?, screen: CGSize, height: CGFloat, bubble: CGSize, beside: Bool = false) -> TourPlan {
        let half = half(height)
        func inside(_ x: CGFloat) -> CGFloat { min(max(x, margin + half), max(screen.width - margin - half, margin + half)) }
        func left(_ x: CGFloat) -> CGFloat { min(max(x - bubble.width / 2, margin), max(screen.width - margin - bubble.width, margin)) }
        /// The tail stays clear of the round corners.
        func along(_ v: CGFloat, _ length: CGFloat) -> CGFloat { min(max(v, 30), max(length - 30, 30)) }

        guard let target else {
            let feet = min(screen.height * 0.64, screen.height - margin)
            let at = TourStance(x: screen.width / 2, feet: feet, height: height)
            let box = CGRect(x: left(at.x), y: max(feet - height - tail - bubble.height, margin), width: bubble.width, height: bubble.height)
            return TourPlan(stand: at, bubble: box, tail: .bottom(along(at.x - box.minX, box.width)), points: .nowhere)
        }

        let above = target.minY - gap, below = screen.height - target.maxY - gap
        let need = height + tail + bubble.height + margin / 2
        // Its hand is a little to the right of its feet.
        let x = inside(target.midX - height * 0.16)
        let low = target.midY > screen.height / 2

        if !beside, above >= need, low || below < need {
            let box = CGRect(x: left(x), y: above - height - tail - bubble.height, width: bubble.width, height: bubble.height)
            return TourPlan(stand: .init(x: x, feet: above, height: height), bubble: box,
                            tail: .bottom(along(x - box.minX, box.width)), points: .down)
        }
        if !beside, below >= need {
            let feet = target.maxY + gap + height
            let box = CGRect(x: left(x), y: feet + tail, width: bubble.width, height: bubble.height)
            return TourPlan(stand: .init(x: x, feet: feet, height: height), bubble: box,
                            tail: .top(along(x - box.minX, box.width)), points: .up)
        }

        // A big target, or one that asks for it: side by side on the roomier side, over its edge when there is no other way.
        let row = max(height, bubble.height), under = below >= above
        let top = under ? min(target.maxY + gap, screen.height - margin / 2 - row) : max(above - row, margin / 2)
        let onRight = target.midX > screen.width * 0.6
        let at = TourStance(x: onRight ? screen.width - margin - half : margin + half, feet: top + row, height: height)
        let box = CGRect(x: onRight ? at.x - half - tail - bubble.width : at.x + half + tail,
                         y: top + (row - bubble.height) / 2, width: bubble.width, height: bubble.height)
        let mouth = along(at.feet - height * 0.55 - box.minY, box.height)
        return TourPlan(stand: at, bubble: box, tail: onRight ? .trailing(mouth) : .leading(mouth), points: under ? .up : .down)
    }

    /// The bubble alone, under the button the bunny has jumped into.
    static func landed(button: CGRect, screen: CGSize, bubble: CGSize) -> TourPlan {
        let x = min(max(button.midX - bubble.width / 2, margin), screen.width - margin - bubble.width)
        let box = CGRect(x: x, y: button.maxY + gap + tail, width: bubble.width, height: bubble.height)
        return TourPlan(stand: .init(x: button.midX, feet: button.maxY, height: 0), bubble: box,
                        tail: .top(min(max(button.midX - x, 30), bubble.width - 30)), points: .nowhere)
    }
}
