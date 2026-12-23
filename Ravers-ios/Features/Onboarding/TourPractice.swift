//
//  TourPractice.swift
//  The practice card of the app tour (Android TourPractice.kt). A swipe on a real card would send a like to a real
//  person, so this one stands in for it.
//

import SwiftUI

/// Which way a card was swiped, once it went far enough.
enum TourSwipe: Equatable {
    case like, pass
    static func of(_ x: CGFloat) -> TourSwipe? { x > 80 ? .like : (x < -80 ? .pass : nil) }
}

struct TourSwipeCard: View {
    let tour: Walkthrough
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var x: CGFloat = 0
    @State private var passed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        VStack(spacing: RvSpace.m) {
            if tour.done {
                HStack(spacing: RvSpace.m) {
                    face("headphones")
                    Image(systemName: "heart.fill").font(.system(size: 34)).foregroundStyle(Rv.red)
                    face("person.fill")
                }
                Text("It's a Match").rvStyle(RvType.displayM).foregroundStyle(Rv.text)
            } else {
                face("headphones")
                VStack(spacing: RvSpace.xxs) {
                    Text("Practice raver").rvStyle(RvType.title).foregroundStyle(Rv.text)
                    Text(passed ? "That's a pass. Now try right." : "Techno, sunrise sets, front left").rvStyle(RvType.label)
                        .foregroundStyle(Rv.textMuted)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Rv.surface2))
        .overlay(shape.strokeBorder(x > 20 || tour.done ? Rv.success : (x < -20 ? Rv.textDim : Rv.hairline12), lineWidth: abs(x) > 20 || tour.done ? 2 : 1))
        .overlay(alignment: .topLeading) { stamp("Like", Rv.success).opacity(tour.done ? 0 : Double(max(x, 0) / 80)) }
        .overlay(alignment: .topTrailing) { stamp("Pass", Rv.textMuted).opacity(tour.done ? 0 : Double(max(-x, 0) / 80)) }
        .contentShape(shape)
        .offset(x: x)
        .rotationEffect(.degrees(reduced ? 0 : Double(x) / 18), anchor: .bottom)
        .gesture(DragGesture().onChanged { if !tour.done { x = $0.translation.width } }.onEnded { _ in settle(TourSwipe.of(x)) })
        .accessibilityHidden(true)
    }

    private func face(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 30)).foregroundStyle(Rv.red)
            .frame(width: 72, height: 72).background(Circle().fill(Color.black))
    }

    private func stamp(_ text: String, _ color: Color) -> some View {
        Text(text).rvStyle(RvType.title).foregroundStyle(color)
            .padding(.horizontal, RvSpace.m).padding(.vertical, RvSpace.xs)
            .overlay(RoundedRectangle(cornerRadius: RvRadius.thumb).strokeBorder(color, lineWidth: 2))
            .padding(RvSpace.l)
    }

    private func settle(_ way: TourSwipe?) {
        withAnimation(reduced ? nil : .spring(response: 0.4, dampingFraction: 0.72)) {
            x = 0
            if way == .like { tour.pressed(.swipe) }
            if way == .pass { passed = true }
        }
    }
}
