//
//  TourBunny.swift
//  The full-body Rave Bunny of the app tour (Android TourBunny.kt). Its moves are short picture loops rendered from the
//  mascot's 3D file (mascot/scripts/tour.py). It walks, climbs and hops from button to button.
//

import SwiftUI

/// The bunny's moves. The names are the picture names in Resources/Tour.
enum TourMove: String, CaseIterable {
    case wave, swipe, scan, love, signal, dance, thumbsup, peace, hop
    case walkl, walkr, climb, up, down, tap, cheer, duck

    var count: Int {
        switch self {
        case .hop, .climb, .duck: 8
        case .cheer: 10
        case .walkl, .walkr, .up, .down, .tap: 12
        default: 16
        }
    }
    /// Pictures a second.
    var rate: Double {
        switch self {
        case .cheer, .duck: 14
        case .tap: 16
        default: 12
        }
    }
    var files: [URL?] { (0..<count).map { Bundle.main.url(forResource: String(format: "%@_%02d", rawValue, $0), withExtension: "webp") } }

    /// Needed at every step.
    static let always: Set<TourMove> = [.hop, .walkl, .walkr, .climb, .up, .down, .tap, .cheer, .duck]
}

/// What the bunny does `seconds` after it arrived: its own move, then pointing, then a tapping foot now and again.
func tourIdleMove(_ own: TourMove?, _ points: TourPlan.Points, _ seconds: Double) -> TourMove {
    let point: TourMove = switch points {
    case .up: .up
    case .down: .down
    case .nowhere: own ?? .wave
    }
    if points == .nowhere { return point }
    if let own, seconds < 2.7 { return own }
    return seconds >= 8 && (seconds - 8).truncatingRemainder(dividingBy: 6) < 2.25 ? .tap : point
}

/// The pictures in memory: the walking ones, and the moves this step and the next one need.
@MainActor
final class TourFrames {
    static let shared = TourFrames()
    private var ready: [TourMove: [UIImage]] = [:]
    private var wanted: Set<TourMove> = []
    private var latest: UIImage?

    func want(_ moves: Set<TourMove>) async {
        wanted = moves
        ready = ready.filter { moves.contains($0.key) }
        // Walking in comes first.
        let order: [TourMove] = [.walkr, .walkl, .climb, .hop]
        let sorted = moves.sorted { (order.firstIndex(of: $0) ?? 9) < (order.firstIndex(of: $1) ?? 9) }
        for move in sorted where ready[move] == nil {
            let files = move.files.compactMap { $0 }
            let pictures = await Task.detached(priority: .userInitiated) {
                files.compactMap { UIImage(contentsOfFile: $0.path)?.preparingForDisplay() }
            }.value
            if wanted.contains(move), !pictures.isEmpty { ready[move] = pictures }
        }
    }

    func has(_ move: TourMove) -> Bool { ready[move] != nil }

    func picture(_ move: TourMove, at i: Int) -> UIImage? {
        if let set = ready[move] { latest = set[i % set.count] }
        return latest
    }

    func clear() { wanted = []; ready = [:]; latest = nil }
}

/// Where the bunny is and what it is doing. The overlay tells it to go; the drawing reads it.
@MainActor
final class TourPen {
    var at: TourStance?
    var plan: TourPlan?
    /// The size and place of the area the tour draws in.
    var area: CGRect = .zero
    private(set) var legs: [TourLeg] = []
    private(set) var leftAt: Date = .distantPast
    private var fromHeight: CGFloat = 0
    private var toHeight: CGFloat = 0
    var arrivedAt: Date = .distantPast
    /// A cheer or a stomp in between.
    var extra: (move: TourMove, from: Date)?
    /// The jump into the button.
    var jump: (from: TourStance, to: CGPoint, at: Date)?
    static let jumpSeconds = 0.9

    /// Sends the bunny on its way and says how long it takes.
    func go(to: TourStance) -> Double {
        // The first time it walks in from the side.
        let from = at ?? TourStance(x: -to.height * 0.5, feet: to.feet, height: to.height)
        fromHeight = from.height; toHeight = to.height
        legs = TourPath.legs(from: from, to: to)
        leftAt = .now; extra = nil; jump = nil
        return TourPath.seconds(legs)
    }

    /// Somebody can't wait.
    func hurry() { legs = [] }
    var onItsWay: Bool { TourPath.at(Date.now.timeIntervalSince(leftAt), legs) != nil }

    struct Look { var at: TourStance; var rise: CGFloat = 0; var move: TourMove; var picture: Int; var opacity = 1.0; var shadow = 1.0 }

    /// `resting` is what it does when it stands still.
    func look(_ now: Date, stand: TourStance, resting: (TourMove, Double)) -> Look {
        if let jump {
            let t = min(now.timeIntervalSince(jump.at) / Self.jumpSeconds, 1), e = tourHopTravel(t)
            let height = jump.from.height + (52 - jump.from.height) * e
            let spot = TourStance(x: jump.from.x + (jump.to.x - jump.from.x) * e,
                                  feet: jump.from.feet + (jump.to.y + 26 - jump.from.feet) * e, height: height)
            return Look(at: spot, rise: tourHopRise(t) * 50, move: .hop, picture: Int(t * 7), opacity: 1 - max(0, (t - 0.85) / 0.15), shadow: 0)
        }
        let time = now.timeIntervalSince(leftAt)
        if let (leg, part) = TourPath.at(time, legs) {
            let whole = TourPath.seconds(legs)
            let height = fromHeight + (toHeight - fromHeight) * (whole > 0 ? time / whole : 1)
            let e = leg.kind == .drop ? tourHopTravel(part) : part * part * (3 - 2 * part) * 0.35 + part * 0.65
            let here = TourStance(x: leg.from.x + (leg.to.x - leg.from.x) * e, feet: leg.from.y + (leg.to.y - leg.from.y) * e, height: height)
            at = here
            // One round of steps for every bit of the way, so the feet don't slide.
            let steps = leg.way * e / (height * 0.72)
            switch leg.kind {
            case .walk: return Look(at: here, move: leg.to.x < leg.from.x ? .walkl : .walkr, picture: Int(steps * 12))
            case .climb: return Look(at: here, move: .climb, picture: Int(steps * 8), shadow: 0)
            case .drop: return Look(at: here, rise: tourHopRise(part) * 34, move: .hop, picture: Int(part * 7), shadow: 0)
            }
        }
        // The page can move a little under its feet: the bunny rides along.
        var here = stand
        if let was = at { here.feet = was.feet + (stand.feet - was.feet) * 0.25; here.x = was.x + (stand.x - was.x) * 0.25 }
        at = here
        if let extra {
            let t = now.timeIntervalSince(extra.from)
            if t < Double(extra.move.count) / extra.move.rate { return Look(at: here, move: extra.move, picture: Int(max(t, 0) * extra.move.rate)) }
            self.extra = nil
        }
        return Look(at: here, move: resting.0, picture: Int(max(resting.1, 0) * resting.0.rate))
    }
}

/// Draws the bunny. `stand` is where it belongs now.
struct TourBunny: View {
    let pen: TourPen
    let stand: TourStance
    let points: TourPlan.Points
    let own: TourMove?
    /// After a press: the move, and when it started.
    let after: (TourMove, Date)?

    @Environment(\.accessibilityReduceMotion) private var reduced
    /// Width of a picture for its height, and the empty bit under its shoes.
    private static let shape: CGFloat = 0.88
    private static let sole: CGFloat = 0.055

    static func height(_ screen: CGSize) -> CGFloat { min(max(screen.height * 0.18, 100), 150) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduced)) { ctx in
            let f = look(ctx.date)
            ZStack {
                Ellipse().fill(.black.opacity(0.55)).blur(radius: 5)
                    .frame(width: f.at.height * 0.5, height: 11)
                    .position(x: f.at.x, y: f.at.feet - 2)
                    .opacity(f.shadow * f.opacity)
                Group {
                    if let picture = TourFrames.shared.picture(f.move, at: f.picture) { Image(uiImage: picture).resizable() } else { Color.clear }
                }
                .frame(width: f.at.height * Self.shape, height: f.at.height)
                .background {
                    RadialGradient(colors: [Rv.buttonRed.opacity(0.30), .clear], center: .center, startRadius: 0, endRadius: f.at.height * 0.6)
                        .frame(width: f.at.height * 1.2, height: f.at.height * 1.2)
                }
                .position(x: f.at.x, y: f.at.feet - f.at.height * (0.5 - Self.sole) - f.rise)
                .opacity(f.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func look(_ now: Date) -> TourPen.Look {
        // Still picture: the middle of the move.
        if reduced { return .init(at: stand, move: after?.0 ?? tourIdleMove(nil, points, 0), picture: 4) }
        if let (move, from) = after {
            let t = now.timeIntervalSince(from)
            // Ducking happens once; a cheer goes on.
            let time = move == .duck ? min(t, Double(move.count - 1) / move.rate) : t
            return pen.look(now, stand: stand, resting: (move, time))
        }
        let t = now.timeIntervalSince(pen.arrivedAt)
        return pen.look(now, stand: stand, resting: (tourIdleMove(own, points, t), t))
    }
}
