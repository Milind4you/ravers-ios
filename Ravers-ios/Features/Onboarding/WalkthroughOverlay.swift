//
//  WalkthroughOverlay.swift
//  The tour on screen (Android WalkthroughOverlay.kt). The page behind is dimmed and one real button shows through.
//  Only that button takes touches; Rave Bunny walks to it and says what it does.
//

import SwiftUI

struct WalkthroughOverlay: View {
    let tour: Walkthrough
    /// The pass covers the whole screen, so the tour is drawn on it as well.
    var onPass = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var pen = TourPen()
    @State private var bubble = CGSize(width: 270, height: 150)
    /// The bunny is at the lit button.
    @State private var arrived = false
    @State private var pressedAt: Date?
    /// Presses in the wrong place.
    @State private var misses = 0

    private var mine: Bool { (tour.page == .qr) == onPass }

    var body: some View {
        GeometryReader { geo in
            let area = geo.frame(in: .global)
            if let index = tour.index, let step = tour.step {
                Group {
                    if mine { stage(step, index, area).task(id: index) { await play(step, index) } }
                    else { Color.black.opacity(0.62).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { } }
                }
                .transition(.opacity)
            }
        }
        .animation(reduced ? nil : RvMotion.easeOut, value: tour.active)
        .task(id: tour.done) {
            // One clock for both places, or closing the pass would stop it.
            guard !onPass, tour.done, let index = tour.index, let step = tour.step else { return }
            try? await Task.sleep(for: .seconds(step.praise == nil ? 0.65 : 2))
            if !Task.isCancelled { tour.moveOn(from: index) }
        }
        .onChange(of: tour.done) { _, now in pressedAt = now ? .now : nil }
        .onChange(of: tour.active) { _, now in if !now, !onPass { pen = TourPen(); TourFrames.shared.clear() } }
        .sensoryFeedback(.success, trigger: tour.done) { _, now in now }
        .sensoryFeedback(.impact(weight: .light), trigger: arrived) { _, now in now }
        .sensoryFeedback(.warning, trigger: misses)
    }

    // MARK: The way

    /// Waits until the lit button stands still, then walks there.
    private func play(_ step: TourStep, _ index: Int) async {
        arrived = false
        let next = TourStep.all[min(index + 1, TourStep.all.count - 1)]
        Task { await TourFrames.shared.want(TourMove.always.union([step.move, next.move, step.praise == nil ? nil : .love].compactMap { $0 })) }
        let limit = Date.now.addingTimeInterval(3.5)
        var last: CGRect?, steady = 0
        while !Task.isCancelled {
            let now = place(step, pen.area)
            if step.spot != .bunny {
                steady = now != nil && now == last ? steady + 1 : 0
                last = now
            } else { steady += 1 }
            if steady >= 2, reduced || TourFrames.shared.has(.walkr) { break }
            if Date.now > limit {
                if now == nil, step.spot.mayBeMissing { tour.skipMissing(from: index); return }
                break
            }
            try? await Task.sleep(for: .milliseconds(90))
        }
        guard !Task.isCancelled, let plan = pen.plan else { return }
        if !reduced {
            _ = pen.go(to: plan.stand)
            while pen.onItsWay, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
        }
        guard !Task.isCancelled else { return }
        pen.arrivedAt = .now
        withAnimation(reduced ? nil : .spring(response: 0.34, dampingFraction: 0.72)) { arrived = true }
        tour.settle()
        guard step.spot == .button else { return }
        try? await Task.sleep(for: .seconds(1.9))
        guard !Task.isCancelled else { return }
        if !reduced, let at = pen.at, let button = place(step, pen.area) {
            pen.jump = (at, CGPoint(x: button.midX, y: button.midY), .now)
            try? await Task.sleep(for: .seconds(TourPen.jumpSeconds))
            guard !Task.isCancelled else { return }
        }
        withAnimation(reduced ? nil : .spring(response: 0.4, dampingFraction: 0.8)) { tour.land() }
    }

    /// The lit button inside the area the tour draws in.
    private func place(_ step: TourStep, _ area: CGRect) -> CGRect? {
        guard let r = tour.places[step.spot], r.width > 1, r.height > 1 else { return nil }
        // A tab lights up at the size of the pill behind the open one.
        let pill: CGFloat = if case .tab = step.spot { RvSpace.s } else { 0 }
        let here = r.offsetBy(dx: -area.minX, dy: -area.minY).insetBy(dx: 0, dy: pill)
        let seen = here.intersection(CGRect(origin: .zero, size: area.size))
        return seen.isNull || seen.width < 8 || seen.height < 8 ? nil : seen
    }

    private func plan(_ step: TourStep, _ target: CGRect?, _ size: CGSize) -> TourPlan {
        if tour.landed, let target { return .landed(button: target, screen: size, bubble: bubble) }
        let height = step.spot == .bunny ? min(size.height * 0.36, 280) : TourBunny.height(size)
        // The arrows at the top left: the page they close stays in view.
        return .make(target: target, screen: size, height: height, bubble: bubble, beside: step.spot == .back || step.spot == .closeQr)
    }

    // MARK: The stage

    private func stage(_ step: TourStep, _ index: Int, _ area: CGRect) -> some View {
        let target = place(step, area)
        let plan = plan(step, target, area.size)
        let _ = { pen.plan = plan; pen.area = area }()
        let lit = arrived && !tour.done && (step.spot != .button || tour.landed)
        return ZStack(alignment: .topLeading) {
            dim(step, lit ? target : nil, area)
            if step.spot == .swipe {
                TourSwipeCard(tour: tour)
                    .frame(width: min(area.width - 96, 300), height: min(area.height * 0.3, 230))
                    .background { Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { tour.place(.swipe, $0) } }
                    .position(x: area.width / 2, y: area.height * 0.165 + min(area.height * 0.3, 230) / 2)
                    .allowsHitTesting(arrived)
                    .transition(.opacity)
            }
            if lit, let target {
                TourRing(misses: misses, radius: radius(step, target))
                    .frame(width: target.width + 8, height: target.height + 8)
                    .position(x: target.midX, y: target.midY)
                    // `position` fills the screen, so it has to close in on the button and not on the middle.
                    .transition(.scale(scale: 1.5, anchor: UnitPoint(x: target.midX / area.width, y: target.midY / area.height)).combined(with: .opacity))
            }
            if !tour.landed {
                TourBunny(pen: pen, stand: plan.stand, points: plan.points, own: step.move, after: reaction(step))
            }
            if arrived, step.spot != .swipe || !tour.done { bunnyTouch(step, plan) }
            TourBubble(tour: tour, step: step, tail: plan.tail)
                .frame(width: TourPlan.bubbleWidth(area.size, TourBunny.height(area.size)))
                .frame(maxHeight: area.height * 0.46, alignment: .top)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { measured($0) }
                .scaleEffect(shown(step) || reduced ? 1 : 0.6, anchor: anchor(plan))
                .opacity(shown(step) ? 1 : 0)
                .allowsHitTesting(shown(step))
                .offset(x: plan.bubble.minX, y: plan.bubble.minY)
                .accessibilityHidden(!shown(step))
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
    }

    /// Its place depends on its size, and its size is rounded to pixels where it stands. Following a change smaller
    /// than a point would go back and forth forever.
    private func measured(_ size: CGSize) {
        guard size.height > 40, abs(size.width - bubble.width) > 1 || abs(size.height - bubble.height) > 1 else { return }
        bubble = size
    }

    /// The bubble goes away while the bunny is moving. A step worth a moment keeps it for the praise.
    private func shown(_ step: TourStep) -> Bool { arrived && (!tour.done || step.praise != nil) }

    private func anchor(_ plan: TourPlan) -> UnitPoint {
        let w = max(plan.bubble.width, 1), h = max(plan.bubble.height, 1)
        return switch plan.tail {
        case .top(let x): UnitPoint(x: x / w, y: 0)
        case .bottom(let x): UnitPoint(x: x / w, y: 1)
        case .leading(let y): UnitPoint(x: 0, y: y / h)
        case .trailing(let y): UnitPoint(x: 1, y: y / h)
        }
    }

    private func reaction(_ step: TourStep) -> (TourMove, Date)? {
        guard tour.done, let pressedAt else { return nil }
        return (step.spot == .swipe ? .love : (step.opensPage ? .duck : .cheer), pressedAt)
    }

    /// Tapping the bunny starts the tour; after that it just gets a cheer.
    private func bunnyTouch(_ step: TourStep, _ plan: TourPlan) -> some View {
        let h = plan.stand.height
        return Color.clear.frame(width: h * 0.6, height: h * 0.9).contentShape(Rectangle())
            .onTapGesture { if step.spot == .bunny { tour.pressed(.bunny) } else { pen.extra = (.cheer, .now) } }
            .position(x: plan.stand.x, y: plan.stand.feet - h * 0.45)
            .accessibilityHidden(true)
            .allowsHitTesting(!tour.landed)
    }

    private func radius(_ step: TourStep, _ target: CGRect) -> CGFloat {
        switch step.spot {
        case .party, .swipe, .qr, .noPass, .offline: 24
        case .pass: RvRadius.control + 4
        case .feedback: 12
        default: min(target.width, target.height) / 2 + 4
        }
    }

    private func dim(_ step: TourStep, _ target: CGRect?, _ area: CGRect) -> some View {
        // Drawn past the safe area, so the hole is measured from the top of the screen.
        GeometryReader { full in
            let off = full.frame(in: .global).origin
            let hole = target.map { $0.insetBy(dx: -4, dy: -4).offsetBy(dx: area.minX - off.x, dy: area.minY - off.y) }
            let shape = TourHole(hole: hole, radius: target.map { radius(step, $0) } ?? 0)
            ZStack {
                shape.fill(.black.opacity(tour.done && step.opensPage ? 0.3 : (onPass ? 0.45 : 0.66)), style: FillStyle(eoFill: true))
                    // Every touch outside the lit button stops here.
                    .contentShape(shape, eoFill: true)
                    .onTapGesture { missed() }
                if let hole, step.spot.lookOnly {
                    Color.clear.contentShape(Rectangle()).frame(width: hole.width, height: hole.height)
                        .onTapGesture { tour.pressed(step.spot) }
                        .position(x: hole.midX, y: hole.midY)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// On the way: hurry up. Standing there: point it out again.
    private func missed() {
        if !arrived { pen.hurry(); return }
        guard !tour.done else { return }
        misses += 1
        pen.extra = (.tap, .now)
    }
}

private struct TourHole: Shape {
    let hole: CGRect?
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        if let hole { p.addRoundedRect(in: hole, cornerSize: CGSize(width: radius, height: radius), style: .continuous) }
        return p
    }
}

/// The ring round the lit button. It breathes, and jumps when somebody presses the wrong place.
private struct TourRing: View {
    let misses: Int
    let radius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var wide = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.strokeBorder(Rv.buttonRed, lineWidth: 3)
            if !reduced {
                shape.stroke(Rv.buttonRed, lineWidth: 2).padding(wide ? -14 : 0).opacity(wide ? 0 : 0.9)
                    .onAppear { withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { wide = true } }
            }
        }
        .keyframeAnimator(initialValue: CGFloat(1), trigger: misses) { view, scale in
            view.scaleEffect(reduced ? 1 : scale)
        } keyframes: { _ in
            SpringKeyframe(1.14, duration: 0.14)
            SpringKeyframe(1, duration: 0.3)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - The bubble

private struct TourBubbleShape: Shape {
    let tail: TourPlan.Tail
    func path(in r: CGRect) -> Path {
        let box = Path(roundedRect: r, cornerRadius: 20, style: .continuous)
        let w: CGFloat = 11, long = TourPlan.tail
        var t = Path()
        switch tail {
        case .top(let x): t.addLines([.init(x: x - w, y: 1), .init(x: x, y: -long), .init(x: x + w, y: 1)])
        case .bottom(let x): t.addLines([.init(x: x - w, y: r.maxY - 1), .init(x: x, y: r.maxY + long), .init(x: x + w, y: r.maxY - 1)])
        case .leading(let y): t.addLines([.init(x: 1, y: y - w), .init(x: -long, y: y), .init(x: 1, y: y + w)])
        case .trailing(let y): t.addLines([.init(x: r.maxX - 1, y: y - w), .init(x: r.maxX + long, y: y), .init(x: r.maxX - 1, y: y + w)])
        }
        t.closeSubpath()
        return box.union(t)
    }
}

private struct TourBubble: View {
    let tour: Walkthrough
    let step: TourStep
    let tail: TourPlan.Tail
    @AccessibilityFocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Very large text: the bubble scrolls instead of being cut off.
        ViewThatFits(in: .vertical) {
            words
            ScrollView { words }
        }
        .background {
            TourBubbleShape(tail: tail).fill(Rv.surface2)
                .overlay(TourBubbleShape(tail: tail).stroke(Rv.hairline14, lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onChange(of: tour.index, initial: true) { _, _ in focused = true }
        .onChange(of: tour.done) { _, done in
            if done, let praise = step.praise { AccessibilityNotification.Announcement(praise).post() }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                ForEach(TourChapter.allCases, id: \.self) { c in
                    Capsule().fill(c == step.chapter ? Rv.buttonRed : (c.rawValue < step.chapter.rawValue ? Rv.textDim : Rv.hairline14))
                        .frame(width: c == step.chapter ? 18 : 6, height: 6)
                }
            }
            .accessibilityHidden(true)
            .padding(.bottom, RvSpace.s)
            Group {
                if tour.done, let praise = step.praise {
                    Text(praise).rvStyle(RvType.title).foregroundStyle(Rv.text)
                } else {
                    Text(step.title).rvStyle(RvType.title).foregroundStyle(Rv.text)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityValue("Part \(step.chapter.rawValue + 1) of \(TourChapter.allCases.count)")
                        .accessibilityFocused($focused)
                    Text(step.body).rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted).padding(.top, 2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !tour.done { buttons.padding(.horizontal, -RvSpace.xs) } else { Color.clear.frame(height: RvSpace.s) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RvSpace.l).padding(.top, RvSpace.m)
        .padding(.bottom, tour.done ? RvSpace.s : 0)
    }

    private var buttons: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: RvSpace.m))
        return layout {
            if !tour.isLast {
                TextAction("Skip", color: Rv.textMuted) { tour.finish() }.accessibilityLabel("Skip the tour")
            }
            if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
            if !tour.isFirst { TextAction("Back", color: Rv.textMuted) { tour.back() } }
            TextAction(tour.isLast ? "Done" : (tour.isFirst ? "Start" : "Next")) { tour.next() }
        }
    }
}
