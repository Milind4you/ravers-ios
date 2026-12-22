//
//  RaveBunnyView.swift
//  The Rave bunny, the face of the AI planner (Android RaveBunny3d.kt + BunnyMotion.kt). The 3D head is
//  drawn by RaveBunny.metal; BunnyMotion makes it bop, blink, listen, think and jump for joy.
//

import SwiftUI

/// One moment of the Rave bunny. Angles in radians, lengths in bunnies (it is about 2.4 tall).
struct BunnyPose {
    static let restYaw: Float = -0.14
    static let restPitch: Float = 0.06
    static let restEar: Float = 0.2
    /// The canvas is this much larger than the bunny, for the glow, the outlines and the hops.
    static let room: CGFloat = 1.5

    var yaw = BunnyPose.restYaw
    var pitch = BunnyPose.restPitch
    /// Head tilt to the side.
    var roll: Float = 0
    /// How far off the ground it is.
    var hop: Float = 0
    /// Stretch (above 0) and squash (below 0) as it bops.
    var stretch: Float = 0
    /// How far each ear leans outwards. Never below 0, so the ears do not cross.
    var earLeft = BunnyPose.restEar
    var earRight = BunnyPose.restEar
    /// Ears pulled up to listen, 0..1.
    var perk: Float = 0
    /// What the visor shows: sound bars, a moving scan light, happy eyes. With none of them, plain eyes.
    var bars: Float = 0
    var scan: Float = 0
    var joy: Float = 0
    /// 1 is open, 0 is shut.
    var eyes: Float = 1
    /// Height of the sound bars, 0..1.
    var level: Float = 0
    /// Clock for the bars and the scan light, in seconds.
    var time: Float = 0
    /// Outlines moving outwards: how far along they are (wraps at 1) and how strong.
    var echo: Float = 0
    var echoStrength: Float = 0
    /// Red light behind the bunny, 0..1.
    var glow: Float = 0
}

/// How the Rave bunny moves. `step` advances it towards whatever is going on, so it can change its mind
/// halfway without a jump.
final class BunnyMotion {
    private static let turn = Float.pi * 2
    private static let restTempo: Float = 3.2
    private static let joySeconds: Float = 1.1
    /// The shader's clock uses 9 and 5 times this, so it starts over where both are at a full turn.
    private static let loop = turn * 10

    private(set) var pose = BunnyPose()
    private var time: Float = 0
    private var beat: Float = 0
    private var tempo = BunnyMotion.restTempo
    private var joyLeft: Float = 0
    private var lastDate: Date?

    /// Back to the still pose, for reduced motion.
    func reset() { pose = BunnyPose(); time = 0; beat = 0; tempo = Self.restTempo; joyLeft = 0; lastDate = nil }

    /// A happy jump.
    func cheer() { joyLeft = Self.joySeconds }

    /// Advances to `date`, at most 50 ms at a time.
    func advance(to date: Date, listening: Bool, level: Float, thinking: Bool, speaking: Bool) {
        let dt = Float(min(max(date.timeIntervalSince(lastDate ?? date), 0), 0.05))
        lastDate = date
        step(dt, listening: listening, level: level, thinking: thinking, speaking: speaking)
    }

    private func near(_ from: Float, _ to: Float, _ by: Float) -> Float { from + (to - from) * min(by, 1) }

    func step(_ dt: Float, listening: Bool, level: Float, thinking: Bool, speaking: Bool) {
        time += dt
        tempo = near(tempo, thinking ? 5 : Self.restTempo, dt * 4)
        beat = (beat + dt * tempo).truncatingRemainder(dividingBy: Self.turn)
        joyLeft = max(joyLeft - dt, 0)
        let bop = abs(sin(beat))
        // 0 to 1 and back over the jump.
        let jump = max(sin(joyLeft / Self.joySeconds * .pi), 0)

        // Speech has no level to read, so it gets an uneven beat of its own.
        let talk = 0.5 + 0.5 * sin(time * 9) * sin(time * 5.3 + 1)
        let loud: Float = listening ? 0.2 + 0.8 * min(max(level, 0), 1) : (speaking ? talk : 0)

        // An ear flicks every few seconds at rest.
        let since = time.truncatingRemainder(dividingBy: 4.3)
        let flick: Float = (!listening && !thinking && since < 0.4) ? sin(since / 0.4 * .pi) * 0.3 : 0
        let sway: Float = thinking ? 0.2 : (listening ? 0.03 : 0.07)
        let rest: Float = listening ? 0.1 : (thinking ? 0.26 : BunnyPose.restEar)

        let by = dt * 10
        let now = pose
        var p = BunnyPose()
        p.yaw = near(now.yaw, BunnyPose.restYaw + sin(time * 0.8) * (listening ? 0.10 : 0.28), by)
        p.pitch = near(now.pitch, BunnyPose.restPitch + sin(time * 0.57 + 1) * 0.08 + (thinking ? -0.12 : 0), by)
        p.roll = near(now.roll, sin(beat) * (listening ? 0.03 : 0.09), by)
        p.hop = bop * 0.10 + jump * 0.20
        p.stretch = (bop - 0.6) * 0.06 + jump * 0.05
        p.earLeft = max(near(now.earLeft, rest + sin(beat * 2 + 0.6) * sway, dt * 16), 0)
        p.earRight = max(near(now.earRight, rest - sin(beat * 2 + (thinking ? 0.6 : 3.6)) * sway + flick, dt * 16), 0)
        p.perk = near(now.perk, listening ? 0.6 + 0.4 * loud : jump * 0.8, by)
        p.bars = near(now.bars, (listening || speaking) ? 1 : 0, dt * 14)
        p.scan = near(now.scan, (thinking && !listening && !speaking) ? 1 : 0, dt * 14)
        p.joy = near(now.joy, (joyLeft > 0 && !listening && !thinking && !speaking) ? 1 : 0, dt * 14)
        p.eyes = near(now.eyes, time.truncatingRemainder(dividingBy: 3.4) < 0.14 ? 0 : 1, dt * 30)
        p.level = near(now.level, loud, dt * 14)
        p.time = time.truncatingRemainder(dividingBy: Self.loop)
        p.echo = (now.echo + dt * (0.34 + loud * 0.25)).truncatingRemainder(dividingBy: 1)
        p.echoStrength = near(now.echoStrength, listening ? 0.45 + loud * 0.55 : 0, dt * 5)
        p.glow = near(now.glow, 0.5 + 0.15 * bop + 0.35 * loud + 0.3 * jump, by)
        pose = p
    }
}

/// Draws one pose of the bunny, filling the middle 1/`BunnyPose.room` of its frame. Decorative: the caller names it.
struct RaveBunnyCanvas: View {
    let pose: BunnyPose
    var body: some View {
        GeometryReader { geo in
            let s = geo.size
            let p = pose
            Rectangle().fill(Color.white)
                .colorEffect(ShaderLibrary.raveBunny(
                    .float2(Float(s.width), Float(s.height)),
                    .float4(cos(p.yaw), sin(p.yaw), cos(p.pitch), sin(p.pitch)),
                    .float4(cos(p.roll), sin(p.roll), p.hop, p.stretch),
                    .float4(p.earLeft, p.earRight, p.perk, p.eyes),
                    .float4(p.bars, p.scan, p.joy, p.level),
                    .float4(p.glow, p.echo, p.echoStrength, p.time)
                ))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// The same bunny without depth (Android's fallback for older phones). Kept for previews and debugging.

    func flatBunny(_ ctx: GraphicsContext, _ size: CGSize, _ p: BunnyPose) {
        let u = size.height / (2.5 * BunnyPose.room)
        var c = ctx
        c.translateBy(x: size.width / 2, y: size.height / 2 - CGFloat(p.hop - 0.05) * u)
        c.translateBy(x: 0, y: 0.9 * u)
        c.rotate(by: .radians(Double(p.roll)))
        c.translateBy(x: 0, y: -0.9 * u)
        let len = CGFloat(1.0 + 0.14 * p.perk) * u
        func pill(_ g: GraphicsContext, _ r: CGRect, _ color: Color) {
            g.fill(Path(roundedRect: r, cornerRadius: min(r.width, r.height) / 2), with: .color(color))
        }
        for side: CGFloat in [-1, 1] {
            var e = c
            e.translateBy(x: side * 0.29 * u, y: 0.04 * u)
            e.rotate(by: .radians(Double(side) * Double(side < 0 ? p.earLeft : p.earRight)))
            pill(e, CGRect(x: -0.22 * u, y: -len - 0.2 * u, width: 0.44 * u, height: len + 0.4 * u), Rv.bone)
            pill(e, CGRect(x: -0.11 * u, y: -len - 0.06 * u, width: 0.22 * u, height: len - 0.12 * u), Rv.buttonRed)
        }
        c.fill(Path(ellipseIn: CGRect(x: -0.74 * u, y: -0.18 * u, width: 1.48 * u, height: 1.28 * u)), with: .color(Rv.bone))
        c.fill(Path(roundedRect: CGRect(x: -0.76 * u, y: 0.14 * u, width: 1.52 * u, height: 0.44 * u), cornerRadius: 0.2 * u),
               with: .color(Color(red: 0.043, green: 0.043, blue: 0.051)))
        let y = 0.36 * u
        if p.bars > 0.5 {
            for i in -4...4 {
                let h = CGFloat(0.05 + 0.22 * p.level * abs(sin(p.time * 9 + Float(i) * 1.3))) * u
                pill(c, CGRect(x: (CGFloat(i) * 0.115 - 0.032) * u, y: y - h / 2, width: 0.064 * u, height: h), Rv.buttonRed)
            }
        } else if p.scan > 0.5 {
            pill(c, CGRect(x: (CGFloat(sin(p.time * 5)) * 0.33 - 0.15) * u, y: y - 0.055 * u, width: 0.3 * u, height: 0.11 * u), Rv.buttonRed)
        } else {
            for side: CGFloat in [-1, 1] {
                let h = CGFloat(0.04 + 0.19 * p.eyes) * u
                c.fill(Path(roundedRect: CGRect(x: (side * 0.27 - 0.125) * u, y: y - h / 2, width: 0.25 * u, height: h), cornerRadius: 0.07 * u),
                       with: .color(Rv.buttonRed))
            }
        }
        c.fill(Path(ellipseIn: CGRect(x: -0.068 * u, y: 0.64 * u, width: 0.136 * u, height: 0.1 * u)), with: .color(Rv.buttonRed))
    }
}
