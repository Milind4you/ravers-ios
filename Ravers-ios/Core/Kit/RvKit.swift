//
//  RvKit.swift
//  The Android "Rv" design system (core/theme/Theme.kt + core/components/*.kt) ported to SwiftUI, one to one.
//  Every iOS screen that mirrors an Android screen builds from these, so the two apps look the same.
//  Only the bottom tab bar stays iOS (Liquid Glass).
//

import CoreText
import SwiftUI
import UIKit

// MARK: - Tokens (Rv, RvSpace, RvRadius)

enum Rv {
    // Direction 2b (Android core/theme/Theme.kt). Always dark, one red thing per screen.
    static let background = Color.black
    static let base = background
    /// Surface 1: bars, sheets, selected rows, inputs, nav, small cards.
    static let surface0 = Color(hex: 0x0C0D10)
    static let surface1 = surface0
    /// Surface 2: chips, tiles, image mattes, dialogs, cards inside sheets.
    static let surface = Color(hex: 0x121317)
    /// Surface 3: active indicator, secondary buttons, toasts.
    static let surface2 = Color(hex: 0x1A1B21)
    static let surface3 = surface2
    static let pressedSecondary = Color(hex: 0x2C2D32)
    static let overlay = Color.white.opacity(0.06)
    /// Bars are opaque Surface 1 (no blur).
    static let glass = surface0

    static let hairline7 = Color.white.opacity(0.07)
    static let hairline8 = Color.white.opacity(0.08)
    static let hairline9 = Color.white.opacity(0.09)
    static let hairline10 = Color.white.opacity(0.10)
    static let hairline12 = Color.white.opacity(0.12)
    static let hairline14 = Color.white.opacity(0.14)
    /// Input ring and card ring (12%).
    static let border = hairline12
    /// Separator (7%).
    static let hairline = hairline7
    static let controlStroke = Color(hex: 0x8E897D)
    static let borderStrong = Color(hex: 0xF5F2EA).opacity(0.22)

    /// Signal: LIVE dots, venue zones, data.
    static let red = Color(hex: 0xF2051F)
    /// Now and soon only (Tonight, playing now). Never a button or selection fill.
    static let lime = Color(hex: 0xD1F621)
    /// Fill of every red button. Ink label on it.
    static let buttonRed = Color(hex: 0xF20002)
    static let redText = Color(hex: 0xFF4757)
    static let redDeep = Color(hex: 0xA6050D)
    /// 2b: red never fills a surface or marks a selection; old "red tint" fills read as Surface 3.
    static let redTint = Color(hex: 0x24252A)
    /// Label on red: ink.
    static let onRed = Color.black

    static let text = Color(hex: 0xF5F2EA)
    static let bone = text
    static let textMuted = Color(hex: 0xC4BDAC)
    static let muted = textMuted
    static let textDim = Color(hex: 0x8E897D)
    static let dim = textDim
    static let ink = Color.black
    static let ink2 = Color(hex: 0x3D3A33)

    static let success = Color(hex: 0x3DDC97)
    static let warning = Color(hex: 0xFFB020)
    static let stateLayer = Color(hex: 0xF5F2EA).opacity(0.12)
    static let scrim = Color.black.opacity(0.72)

    /// Primary buttons are flat button red in 2b.
    static let redCTA = LinearGradient(colors: [buttonRed, buttonRed], startPoint: .leading, endPoint: .trailing)
    /// Plain black page in 2b (no gradient).
    static let backgroundGradient = LinearGradient(colors: [.black, .black], startPoint: .top, endPoint: .bottom)
    static let imageScrim = LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.45), location: 0.7),
                                                   .init(color: .black.opacity(0.92), location: 1)], startPoint: .top, endPoint: .bottom)
    static let heroScrim = LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0), .init(color: .clear, location: 0.35),
                                                  .init(color: .clear, location: 0.6), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
    /// Missing image: Surface 2 matte.
    static let fallback = LinearGradient(colors: [surface, surface], startPoint: .top, endPoint: .bottom)
}

/// 4-pt scale. Gutter 16 is the screen margin.
enum RvSpace {
    static let xxs: CGFloat = 2, xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16
    static let xl: CGFloat = 24, xxl: CGFloat = 32, xxxl: CGFloat = 48
    static let gutter: CGFloat = 16, touch: CGFloat = 48
    static let cardInner: CGFloat = 20, cardHero: CGFloat = 24
    static let section: CGFloat = 32, block: CGFloat = 48, signOffTop: CGFloat = 64
}

/// Corner radii. Legacy names point at the nearest 2b value.
enum RvRadius {
    static let skeleton: CGFloat = 8, thumb: CGFloat = 12, control: CGFloat = 16, compact: CGFloat = 14
    static let card: CGFloat = 24, sheet: CGFloat = 28, dialog: CGFloat = 24
    static let xs: CGFloat = 8, s: CGFloat = 12, m: CGFloat = 16, l: CGFloat = 24
    /// Pass ticket cut corners (list / full-screen door pass).
    static let ticketS: CGFloat = 12, ticketL: CGFloat = 16
}

/// Motion: micro 150 ms, state 300 ms, ease-out cubic(0.16, 1, 0.3, 1). Honour Reduce Motion at the call site.
enum RvMotion {
    static let micro = 0.15, state = 0.30
    static let easeOut = Animation.timingCurve(0.16, 1, 0.3, 1, duration: state)
    static let easeOutMicro = Animation.timingCurve(0.16, 1, 0.3, 1, duration: micro)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
}

// MARK: - Type (RvType)

/// A text style: font, line height and tracking (em), applied with `.rvStyle(_:)`.
struct RvTextStyle {
    let font: Font
    let size: CGFloat
    let lineHeight: CGFloat
    let tracking: CGFloat   // em
}

enum RvFontFace {
    /// Bricolage Grotesque at a weight, optionally narrowed (Doorlight uses width 75).
    static func display(_ size: CGFloat, weight: CGFloat, width: CGFloat = 100) -> Font {
        let desc = UIFontDescriptor(fontAttributes: [.family: "Bricolage Grotesque"])
            .addingAttributes([UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String):
                                [2003265652: weight, 2003072104: width, 1869640570: 96]])  // wght, wdth, opsz
        return Font(UIFont(descriptor: desc, size: UIFontMetrics(forTextStyle: .title1).scaledValue(for: size)))
    }

    static func body(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        .custom("Geist", size: size, relativeTo: size >= 17 ? .body : .footnote).weight(weight)
    }
}

enum RvType {
    // The 2b scale (Android RvType): 48, 34, 26 display (narrow Bricolage ExtraBold, Title Case), 18, 16, 14, 12 Geist.
    private static func d(_ size: CGFloat, _ line: CGFloat, _ tracking: CGFloat) -> RvTextStyle {
        RvTextStyle(font: RvFontFace.display(size, weight: 800, width: 75), size: size, lineHeight: line, tracking: tracking)
    }
    private static func g(_ size: CGFloat, _ weight: Font.Weight, _ line: CGFloat, tabular: Bool = false, tracking: CGFloat = 0) -> RvTextStyle {
        let f = RvFontFace.body(size, weight)
        return RvTextStyle(font: tabular ? f.monospacedDigit() : f, size: size, lineHeight: line, tracking: tracking)
    }
    private static func m(_ size: CGFloat, _ line: CGFloat) -> RvTextStyle {
        RvTextStyle(font: .custom("Geist Mono", size: size, relativeTo: .footnote).weight(.medium), size: size, lineHeight: line, tracking: 0)
    }

    static let displayXL = d(48, 48, -0.025)
    static let displayL = d(34, 35.7, -0.025)
    static let displayM = d(26, 28.6, -0.02)
    static let displaySignOff = d(40, 40.8, -0.025)
    static let ticketTitle = d(40, 42, -0.025)
    static let ticketAdmits = d(30, 31.5, -0.02)
    static let title = g(18, .semibold, 23.4)
    static let body = g(16, .regular, 24)
    static let label = g(14, .medium, 19.6)
    static let caption = g(12, .regular, 16.2)
    static let mono = g(14, .medium, 19.6, tabular: true)
    static let monoS = g(12, .medium, 16.2, tabular: true)
    static let code = m(14, 19.6)
    static let codeS = m(12, 16.2)
    static let bodyStrong = g(16, .semibold, 24)
    static let labelStrong = g(14, .semibold, 19.6)
    static let labelRegular = g(14, .regular, 19.6)
    static let captionStrong = g(12, .semibold, 16.2)
    /// Eyebrow: Geist 600 12, +18% tracking, caller writes it in capitals.
    static let eyebrow = g(12, .semibold, 16.2, tracking: 0.18)
    static let price = g(16, .semibold, 24, tabular: true)
    static let button = g(16, .semibold, 20)
    static let screenTitle = displayL

    // Legacy aliases, snapped to the scale (as on Android).
    static let displayS = title
    static let titleL = title
    static let titleM = title
    static let titleS = bodyStrong
    static let bodyS = labelRegular
    static let readoutL = RvTextStyle(font: RvFontFace.display(26, weight: 800, width: 75).monospacedDigit(), size: 26, lineHeight: 28.6, tracking: -0.02)
    static let readoutM = g(18, .semibold, 23.4, tabular: true)
}

extension View {
    /// Applies an RvType / DlType style (font, tracking, line spacing).
    func rvStyle(_ s: RvTextStyle) -> some View {
        self.font(s.font)
            .tracking(s.tracking * s.size)
            .lineSpacing(max(0, s.lineHeight - s.size * 1.2))
    }
}

// MARK: - Press feedback (Android `pressable`)

struct RvPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Liquid Glass (iOS 26)

/// The app's Liquid Glass recipes. Every shared button uses these, so the look changes in one place.
enum RvGlass {
    /// Main call to action: red-tinted glass, keeps the brand red.
    static let primary: Glass = .regular.tint(Rv.red).interactive()
    /// Secondary actions and icon buttons: clear dark glass.
    static let standard: Glass = .regular.interactive()
    /// Destructive actions: clear glass with a faint red tint (the label is red).
    static let destructive: Glass = .regular.tint(Rv.red.opacity(0.22)).interactive()
    /// Black tint strength for the floating dark glass panel, so text on it stays readable over photos.
    static let panelLift: Double = 0.35
}

extension View {
    /// A floating dark Liquid Glass panel, inset from the screen edges with the page visible beneath it.
    func rvGlassPanel(maxWidth: CGFloat = 560) -> some View {
        self
            .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.m)
            .frame(maxWidth: maxWidth)
            .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Rv.surface1))
            .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(Rv.hairline10, lineWidth: 1))
            .padding(.horizontal, RvSpace.s)
            .padding(.bottom, RvSpace.xs)
            .frame(maxWidth: .infinity)
    }
}

/// For buttons whose label carries `.glassEffect(... .interactive())`: the glass itself flexes on touch,
/// so the style only dims the label a touch instead of scaling it.
struct RvGlassPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Buttons

enum RvButtonVariant { case primary, secondary, outline, ghost, destructive }

/// 52 regular (Body 600) or 40 small (Label 600); both keep a 48 touch target.
enum RvButtonSize { case regular, small }

/// The app's button (Android RvButton, direction 2b): a flat pill.
/// Primary: button red, ink label (pressed: red deep, bone label). Secondary: bone, ink label.
/// Outline: clear with a 14% ring. Ghost: clear. Destructive: red label and ring.
/// Disabled: clear, dashed bone 22% outline, dim label; `disabledReason` shows a line under it.
struct RvButton: View {
    let title: String
    var variant: RvButtonVariant = .primary
    var enabled = true
    var loading = false
    var symbol: String? = nil
    var height: CGFloat = 52
    var size: RvButtonSize = .regular
    var disabledReason: String? = nil
    var loadingTitle: String? = nil
    let action: () -> Void

    init(_ title: String, variant: RvButtonVariant = .primary, enabled: Bool = true, loading: Bool = false,
         symbol: String? = nil, height: CGFloat = 52, size: RvButtonSize = .regular,
         disabledReason: String? = nil, loadingTitle: String? = nil, action: @escaping () -> Void) {
        self.title = Fmt.calmCaps(title); self.variant = variant; self.enabled = enabled; self.loading = loading
        self.symbol = symbol; self.height = height; self.size = size
        self.disabledReason = disabledReason; self.loadingTitle = loadingTitle; self.action = action
    }

    private var disabled: Bool { !enabled && !loading }
    private var minHeight: CGFloat { size == .small ? 40 : height }

    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.s) {
            Button(action: {
                if variant == .primary || variant == .secondary { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                action()
            }) { EmptyView() }
            .buttonStyle(RvPillStyle(title: loading ? (loadingTitle ?? title) : title, variant: variant, disabled: disabled,
                                     loading: loading, symbol: symbol, minHeight: minHeight, small: size == .small))
            .frame(minHeight: max(minHeight, RvSpace.touch))
            .disabled(!enabled || loading)
            .accessibilityLabel(title)
            .accessibilityValue(loading ? "Working" : (disabled ? (disabledReason ?? "") : ""))

            if disabled, let reason = disabledReason, !reason.isEmpty {
                HStack(spacing: RvSpace.xs) {
                    Image(systemName: "info.circle").font(.system(size: 14))
                    Text(reason).rvStyle(RvType.caption)
                }
                .foregroundStyle(Rv.textMuted)
                .accessibilityHidden(true)
            }
        }
    }
}

private struct RvPillStyle: ButtonStyle {
    let title: String
    let variant: RvButtonVariant
    let disabled: Bool
    let loading: Bool
    let symbol: String?
    let minHeight: CGFloat
    let small: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func colors(_ pressed: Bool) -> (fill: Color, label: Color, ring: Color?) {
        switch variant {
        case .primary: (pressed ? Rv.redDeep : Rv.buttonRed, pressed ? Rv.bone : Rv.ink, nil)
        case .secondary: (pressed ? Rv.muted : Rv.bone, Rv.ink, nil)
        case .outline: (pressed ? Rv.stateLayer : .clear, Rv.bone, pressed ? Rv.borderStrong : Rv.hairline14)
        case .ghost: (pressed ? Rv.stateLayer : .clear, Rv.bone, nil)
        case .destructive: (pressed ? Rv.buttonRed.opacity(0.14) : .clear, Rv.buttonRed, Rv.buttonRed.opacity(pressed ? 0.7 : 0.55))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let c = colors(configuration.isPressed)
        let label = disabled ? Rv.textDim : c.label
        return HStack(spacing: RvSpace.s) {
            if loading {
                ProgressView().controlSize(.small).tint(label)
            } else if let symbol {
                Image(systemName: symbol).font(.system(size: small ? 14 : 17, weight: .semibold))
            }
            Text(title).rvStyle(small ? RvType.labelStrong : RvType.button).lineLimit(2).multilineTextAlignment(.center)
        }
        .foregroundStyle(label)
        .padding(.horizontal, small ? RvSpace.l : RvSpace.xl)
        .padding(.vertical, RvSpace.s)
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .background(Capsule().fill(disabled ? .clear : c.fill))
        .overlay {
            if disabled {
                Capsule().strokeBorder(Rv.borderStrong, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            } else if let ring = c.ring {
                Capsule().strokeBorder(ring, lineWidth: 1)
            }
        }
        .contentShape(Capsule())
        .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
        .animation(.timingCurve(0.16, 1, 0.3, 1, duration: RvMotion.micro), value: configuration.isPressed)
    }
}

/// Round Liquid Glass icon button with a 48pt touch target (Android CircleIconButton).
/// `background` is kept for older call sites; glass replaces the fill (it reads over photos on its own).
struct CircleIconButton: View {
    let symbol: String
    var size: CGFloat = 44
    var iconSize: CGFloat = 20
    var tint: Color = Rv.text
    var background: Color = .clear
    var label: String
    var dot = false
    let action: () -> Void

    /// 2b round header button (Android RvHeaderIconButton): 44 circle, 1pt 12% ring, bone icon, 48 touch.
    /// `background` is only for buttons over photos (pass a dark scrim there).
    init(_ symbol: String, label: String, size: CGFloat = 44, iconSize: CGFloat = 20, tint: Color = Rv.text,
         background: Color = .clear, dot: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.size = size; self.iconSize = iconSize
        self.tint = tint; self.background = background; self.dot = dot; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .regular))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(Circle().fill(background))
                .overlay(Circle().strokeBorder(Rv.hairline12, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if dot {
                        Circle().fill(Rv.red).frame(width: 8, height: 8)
                            .padding(2).background(Circle().fill(Rv.background))
                    }
                }
                .frame(width: max(size, RvSpace.touch), height: max(size, RvSpace.touch))
                .contentShape(Rectangle())
        }
        .buttonStyle(RvPressStyle(scale: 0.94))
        .accessibilityLabel(label)
    }
}

/// The back button used by every pushed screen.
struct RvBackButton: View {
    var overImage = false
    let action: () -> Void
    @Environment(Walkthrough.self) private var tour: Walkthrough?
    var body: some View {
        CircleIconButton("arrow.left", label: "Back", background: overImage ? .black.opacity(0.45) : .clear) { tour?.pressed(.back); action() }
            .tourSpot(.back)
    }
}

/// Inline text action ("Edit", "Resend code") with a 48pt hit area.
struct TextAction: View {
    let text: String
    var color: Color = Rv.text
    var enabled = true
    let action: () -> Void
    init(_ text: String, color: Color = Rv.text, enabled: Bool = true, action: @escaping () -> Void) {
        self.text = Fmt.calmCaps(text); self.color = color; self.enabled = enabled; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(text).rvStyle(RvType.labelStrong).foregroundStyle(color)
                .frame(minHeight: RvSpace.touch).padding(.horizontal, RvSpace.xs).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.4)
    }
}

// MARK: - Headers and structure

/// The small line under a tab-root title: the city on Party, the party on Community.
struct ContextLine {
    let text: String
    var clickLabel: String? = nil
    var onClick: (() -> Void)? = nil
}

/// Red pin, the text in Label Muted (one line), then a chevron when it opens a picker. 48 touch.
struct RvContextLine: View {
    let line: ContextLine
    var body: some View {
        let row = HStack(spacing: 6) {
            Image(systemName: "mappin").font(.system(size: 14, weight: .semibold)).foregroundStyle(Rv.red)
            Text(line.text).rvStyle(RvType.label).foregroundStyle(Rv.textMuted).lineLimit(1)
            if line.onClick != nil {
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Rv.textMuted)
            }
        }
        .frame(minHeight: RvSpace.touch)
        if let onClick = line.onClick {
            Button(action: onClick) { row.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(line.text)
                .accessibilityHint(line.clickLabel ?? "")
        } else {
            row.accessibilityElement(children: .combine)
        }
    }
}

/// Tab-root top bar (Android RvRootTopBar, 2b): Display L title in Title case (or the wordmark),
/// optional context line under it, round outlined buttons on the right. `eyebrow` is kept for old call
/// sites and ignored, as on Android.
struct TabHeader<Trailing: View>: View {
    let title: String
    var eyebrow: String? = nil
    var contextLine: ContextLine? = nil
    var logo = false
    /// Leaves room at the end for the AI planner button, which floats above the page.
    var plannerSlot = false
    @ViewBuilder var trailing: Trailing

    init(_ title: String, eyebrow: String? = nil, contextLine: ContextLine? = nil, logo: Bool = false, plannerSlot: Bool = false,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title; self.eyebrow = eyebrow; self.contextLine = contextLine; self.logo = logo; self.plannerSlot = plannerSlot
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: RvSpace.s) {
                Group {
                    if logo {
                        RvWordmark(width: 148).accessibilityLabel("RAVERS.IN, \(title)")
                    } else {
                        Text(title).rvStyle(RvType.displayL).foregroundStyle(Rv.text)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: RvSpace.s)
                HStack(spacing: RvSpace.s) {
                    trailing
                    if plannerSlot { Color.clear.frame(width: RvSpace.touch, height: RvSpace.touch) }
                }
            }
            .frame(minHeight: RvSpace.touch)
            if let contextLine { RvContextLine(line: contextLine) }
        }
        .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.s)
    }
}

/// Top bar for pushed screens: back button, optional title, trailing actions.
struct RvTopBar<Actions: View>: View {
    var title: String? = nil
    var overImage = false
    let onBack: (() -> Void)?
    @ViewBuilder var actions: Actions

    init(_ title: String? = nil, overImage: Bool = false, onBack: (() -> Void)?, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title; self.overImage = overImage; self.onBack = onBack; self.actions = actions()
    }

    var body: some View {
        HStack(spacing: 0) {
            if let onBack { RvBackButton(overImage: overImage, action: onBack) }
            if let title {
                Text(title).rvStyle(RvType.titleM).foregroundStyle(Rv.text).lineLimit(1)
                    .padding(.horizontal, RvSpace.s).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            HStack { actions }
        }
        .frame(minHeight: 56)
        .padding(.horizontal, RvSpace.gutter - RvSpace.xs - 4)
    }
}

/// Eyebrow (Android RvEyebrow, 2b): spaced capitals, red text by default. `dot` (6pt red) only for something live.
struct Eyebrow: View {
    let text: String
    var color: Color = Rv.redText
    var dot = false
    init(_ text: String, color: Color = Rv.redText, dot: Bool = false) {
        // Older screens wrote "// LABEL"; 2b eyebrows are the words alone.
        self.text = text.hasPrefix("// ") ? String(text.dropFirst(3)) : text; self.color = color; self.dot = dot
    }
    var body: some View {
        HStack(spacing: RvSpace.s) {
            if dot { Circle().fill(Rv.red).frame(width: 6, height: 6) }
            Text(text.uppercased()).rvStyle(RvType.eyebrow).foregroundStyle(color).lineLimit(2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Section head (Android RvSectionHeader, 2b): Title style in bone, optional subtitle in Label Muted,
/// optional trailing action in Muted ("See all").
struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var action: String? = nil
    var onAction: (() -> Void)? = nil
    init(_ title: String, subtitle: String? = nil, action: String? = nil, onAction: (() -> Void)? = nil) {
        self.title = Fmt.calmCaps(title); self.subtitle = subtitle; self.action = action.map(Fmt.calmCaps); self.onAction = onAction
    }
    var body: some View {
        HStack(alignment: .center, spacing: RvSpace.s) {
            VStack(alignment: .leading, spacing: RvSpace.xs) {
                Text(title).rvStyle(RvType.title).foregroundStyle(Rv.text).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle { Text(subtitle).rvStyle(RvType.label).foregroundStyle(Rv.textMuted) }
            }
            Spacer(minLength: 0)
            if let action, let onAction {
                TextAction(action, color: Rv.textMuted, action: onAction).accessibilityLabel("\(action), \(title)")
            }
        }
        .frame(minHeight: 32)
    }
}

/// Tag (SOON, NEW, BETA): 1pt 14% pill ring, spaced capitals in Muted. Never filled, except `status`
/// (a held state like "Your pass"): soft green fill and a tick.
struct RvTag: View {
    let text: String
    var dot = false
    var status = false
    init(_ text: String, dot: Bool = false, status: Bool = false) { self.text = text; self.dot = dot; self.status = status }
    var body: some View {
        let ink = status ? Rv.success : Rv.textMuted
        HStack(spacing: 6) {
            if dot { Circle().fill(Rv.red).frame(width: 6, height: 6) }
            if status { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
            Text(text.uppercased()).rvStyle(RvType.eyebrow).lineLimit(1)
        }
        .foregroundStyle(ink)
        .padding(.leading, RvSpace.s).padding(.trailing, RvSpace.s - 2).padding(.vertical, 2)
        .background { if status { Capsule().fill(Rv.success.opacity(0.14)) } }
        .overlay { if !status { Capsule().strokeBorder(Rv.hairline14, lineWidth: 1) } }
        .accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

/// Outlined pill (token balance and similar): 44 tall, 1pt 14% ring, Label 600 bone, tabular figures.
struct RvOutlinedPill: View {
    let text: String
    var symbol: String? = nil
    var accessibility: String? = nil
    var onClick: (() -> Void)? = nil
    var body: some View {
        let pill = HStack(spacing: RvSpace.s) {
            if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)) }
            Text(text).rvStyle(RvType.labelStrong).monospacedDigit().lineLimit(1)
        }
        .foregroundStyle(Rv.text)
        .padding(.leading, symbol == nil ? RvSpace.l : RvSpace.m).padding(.trailing, RvSpace.l)
        .frame(minWidth: 44, minHeight: 44)
        .overlay(Capsule().strokeBorder(Rv.hairline14, lineWidth: 1))
        if let onClick {
            Button(action: onClick) { pill.frame(minHeight: RvSpace.touch).contentShape(Rectangle()) }
                .buttonStyle(RvPressStyle()).accessibilityLabel(accessibility ?? text)
        } else {
            pill.accessibilityElement(children: .ignore).accessibilityLabel(accessibility ?? text)
        }
    }
}

/// Hairline divider.
struct RvDivider: View {
    var body: some View { Rectangle().fill(Rv.hairline).frame(height: 1) }
}

/// Card (Android RvCard, 2b): outlined on the page (black, 12% ring), `filled` inside sheets and
/// dialogs (Surface 2, 8% ring). Radius 24, padding 20. Tappable when `onClick` is set.
/// `glass` is kept for old call sites and ignored: 2b has no glass.
struct RvCard<Content: View>: View {
    var padding: CGFloat = RvSpace.cardInner
    var radius: CGFloat = RvRadius.card
    var color: Color? = nil
    var filled = false
    var onClick: (() -> Void)? = nil
    @ViewBuilder var content: Content
    init(padding: CGFloat = RvSpace.cardInner, radius: CGFloat = RvRadius.card, color: Color? = nil, glass: Bool = true,
         filled: Bool = false, onClick: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.padding = padding; self.radius = radius; self.color = color; self.filled = filled
        self.onClick = onClick; self.content = content()
    }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let card = VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(color ?? (filled ? Rv.surface : Rv.background)))
            .overlay(shape.strokeBorder(filled ? Rv.hairline8 : Rv.hairline12, lineWidth: 1))
            .clipShape(shape)
        if let onClick {
            Button(action: onClick) { card.contentShape(shape) }.buttonStyle(RvPressStyle(scale: 0.98))
        } else {
            card
        }
    }
}

/// Feature entry ("Nearby", "Host a rave"): outlined card row, red icon in a ringed circle, title (+ tag),
/// body in Label Muted, chevron when tappable.
struct RvFeatureRow: View {
    let symbol: String
    let title: String
    let body_: String
    var tag: String? = nil
    var onClick: (() -> Void)? = nil
    /// Set when the row is the label of a link, which does the tapping.
    var opens = false
    init(symbol: String, title: String, body: String, tag: String? = nil, opens: Bool = false, onClick: (() -> Void)? = nil) {
        self.symbol = symbol; self.title = title; self.body_ = body; self.tag = tag; self.opens = opens; self.onClick = onClick
    }
    var body: some View {
        RvCard(onClick: onClick) {
            HStack(spacing: RvSpace.l) {
                Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(Rv.red)
                    .frame(width: 40, height: 40)
                    .overlay(Circle().strokeBorder(Rv.hairline12, lineWidth: 1))
                VStack(alignment: .leading, spacing: RvSpace.xxs) {
                    HStack(spacing: RvSpace.s) {
                        Text(title).rvStyle(RvType.title).foregroundStyle(Rv.text).lineLimit(2)
                        if let tag { RvTag(tag) }
                    }
                    Text(body_).rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                }
                Spacer(minLength: 0)
                if opens || onClick != nil { Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(Rv.textDim) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The closing words, as on Android (Brand2b.kt SignOffCopy / ShareCopy).
enum SignOffCopy {
    static let lines = ["Find your night.", "Find your people.", "Dance till sunrise."]
    static let tagline = "Made in India for the love of techno."
}

enum ShareCopy {
    static let eyebrow = "RAVERS.IN"
    static let headline = "Bring your crew"
    static let body = "Parties are better with your people."
    static let prompt = "Know someone who should be here?"
    static let action = "Share"
    static let message = "Parties are better with your people. Find your night on RAVERS.IN."
}

/// The RAVERS.IN wordmark (logo art cropped to the lettering).
struct RvWordmark: View {
    var width: CGFloat = 112
    var body: some View {
        Image("subscription-logo").resizable().scaledToFill()
            .frame(width: width, height: width * 0.27).clipped()
            .offset(x: -width * 46 / 800)
            .accessibilityLabel("RAVERS.IN")
    }
}

/// Closing sign-off for Party, Partner and Shop: 64 above, the lines in the 40pt sign-off style,
/// the tagline with a small red heart, then the wordmark; 48 below.
struct RvSignOff: View {
    var lines: [String] = SignOffCopy.lines
    var tagline: String = SignOffCopy.tagline
    var showWordmark = true
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(lines.joined(separator: "\n")).rvStyle(RvType.displaySignOff).foregroundStyle(Rv.text)
                .accessibilityAddTraits(.isHeader)
            (Text(tagline + " ") + Text(Image(systemName: "heart.fill")).foregroundStyle(Rv.red))
                .rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                .padding(.top, RvSpace.l)
                .accessibilityLabel(tagline)
            if showWordmark { RvWordmark().padding(.top, RvSpace.xl) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, RvSpace.signOffTop).padding(.bottom, RvSpace.block)
        .accessibilityElement(children: .combine)
    }
}

/// Share card ("Bring your crew"): eyebrow, headline, body, hairline, prompt + small Secondary Share pill.
struct RvShareCard: View {
    var url = URL(string: "https://ravers.in")!
    var body: some View {
        RvCard(padding: RvSpace.cardHero) {
            Eyebrow(ShareCopy.eyebrow)
            Text(ShareCopy.headline).rvStyle(RvType.title).foregroundStyle(Rv.text)
                .accessibilityAddTraits(.isHeader).padding(.top, RvSpace.m)
            Text(ShareCopy.body).rvStyle(RvType.label).foregroundStyle(Rv.textMuted).padding(.top, RvSpace.xs)
            Rectangle().fill(Rv.hairline12).frame(height: 1).padding(.vertical, RvSpace.l)
            HStack(spacing: RvSpace.m) {
                Text(ShareCopy.prompt).rvStyle(RvType.label).foregroundStyle(Rv.text)
                Spacer(minLength: 0)
                ShareLink(item: url, subject: Text("RAVERS.IN"), message: Text(ShareCopy.message)) {
                    Label(ShareCopy.action, systemImage: "square.and.arrow.up")
                        .rvStyle(RvType.labelStrong).foregroundStyle(Rv.ink)
                        .padding(.horizontal, RvSpace.l).frame(height: 40)
                        .background(Capsule().fill(Rv.bone))
                        .contentShape(Capsule())
                }
                .buttonStyle(RvPressStyle())
                .fixedSize()
            }
        }
    }
}

/// Rupee price with an optional struck compare-at price.
struct PriceText: View {
    let amount: Int
    var compareAt: Int? = nil
    var style: RvTextStyle = RvType.price
    var color: Color = Rv.text
    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: RvSpace.s) {
            Text(Fmt.rupees(amount)).rvStyle(style).foregroundStyle(color)
            if let c = compareAt, c > amount {
                Text(Fmt.rupees(c)).rvStyle(RvType.mono).strikethrough().foregroundStyle(Rv.textDim)
                    .accessibilityLabel("was \(Fmt.rupees(c))")
            }
        }
    }
}

/// Small translucent capsule label (genres, statuses).
/// Status chip (Android Chip, 2b): 28 tall pill, Surface 3, Caption text as written. Never red.
struct RvChip: View {
    let text: String
    var color: Color = Rv.text
    init(_ text: String, background: Color = Rv.surface3, color: Color = Rv.text) {
        self.text = Fmt.calmCaps(text)
        // Red marks nothing here; a red caller colour reads as plain text.
        self.color = (color == Rv.red || color == Rv.redText) ? Rv.text : color
    }
    var body: some View {
        Text(text).rvStyle(RvType.caption).foregroundStyle(color).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Rv.surface3))
    }
}

// MARK: - States

/// The brand loader: five equaliser bars pumping out of phase.
struct RvLoader: View {
    var color: Color = Rv.red
    var barWidth: CGFloat = 4
    var height: CGFloat = 28
    var bars = 5
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        TimelineView(.animation(paused: reduced)) { ctx in
            let p = reduced ? 0.35 : ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
            HStack(spacing: barWidth * 0.75) {
                ForEach(0..<bars, id: \.self) { i in
                    let wave = sin((p + Double(i) / Double(bars)) * 2 * .pi)
                    Capsule().fill(color).frame(width: barWidth, height: height)
                        .scaleEffect(y: 0.3 + 0.7 * (0.5 + 0.5 * wave))
                }
            }
            .frame(height: height)
        }
        .accessibilityLabel("Loading")
    }
}

/// Shimmering placeholder block.
struct RvSkeleton: View {
    var radius: CGFloat = RvRadius.s
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        TimelineView(.animation(paused: reduced)) { ctx in
            let x = reduced ? -1 : -1 + 3 * ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.3) / 1.3
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: radius).fill(Rv.surface)
                    .overlay(LinearGradient(colors: [.clear, .white.opacity(0.05), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.5).offset(x: geo.size.width * x))
                    .clipShape(RoundedRectangle(cornerRadius: radius))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Centered empty state: red-tinted icon disc, uppercase title, message, optional secondary button.
/// Empty state (2b, start-aligned): Display M title in Title case, Label Muted message, small Secondary action.
struct RvEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.m) {
            Text(Fmt.titleCase(title)).rvStyle(RvType.displayM).foregroundStyle(Rv.text)
                .accessibilityAddTraits(.isHeader)
            Text(message).rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted).frame(maxWidth: 300, alignment: .leading)
            if let actionTitle, let onAction {
                RvButton(actionTitle, variant: .secondary, size: .small, action: onAction)
                    .fixedSize().padding(.top, RvSpace.xs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.xl)
    }
}

/// Error state (2b, start-aligned): offline icon and a Body 600 title, Label Muted message, small "Try again".
struct RvErrorState: View {
    let message: String
    var title = "Couldn't load this"
    var onRetry: (() -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.m) {
            HStack(spacing: RvSpace.s) {
                Image(systemName: "wifi.slash").font(.system(size: 17)).foregroundStyle(Rv.redText)
                Text(title).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text)
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            Text(message).rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted).frame(maxWidth: 300, alignment: .leading)
            if let onRetry {
                RvButton("Try again", variant: .secondary, size: .small, action: onRetry).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.xl)
    }
}

/// Inline banner for non-blocking problems.
struct RvBanner: View {
    let message: String
    var symbol = "exclamationmark.triangle"
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil
    var body: some View {
        HStack(spacing: RvSpace.s) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Rv.warning)
            Text(message).rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
            Spacer(minLength: 0)
            if let actionTitle, let onAction { TextAction(actionTitle, action: onAction) }
        }
        .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.m)
        .background(RoundedRectangle(cornerRadius: RvRadius.control).fill(Rv.surface1))
        .overlay(RoundedRectangle(cornerRadius: RvRadius.control).strokeBorder(Rv.hairline12, lineWidth: 1))
    }
}

// MARK: - Segmented (2b)

/// Pill track with a 12% ring; the selected segment is a Surface 3 pill with the control ring that slides
/// to the chosen option. Selected label bone and bold, the rest muted. 48 touch.
struct RvSegmented: View {
    let options: [String]
    @Binding var selected: Int
    /// What the app tour calls each segment, where it has something to say about one.
    var spots: [Int: TourSpot] = [:]
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let on = i == selected
                Button {
                    if !on { UISelectionFeedbackGenerator().selectionChanged() }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { selected = i }
                } label: {
                    Text(options[i]).rvStyle(on ? RvType.labelStrong : RvType.label)
                        .foregroundStyle(on ? Rv.text : Rv.textMuted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, RvSpace.xs)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if on {
                                Capsule().fill(Rv.surface3)
                                    .overlay(Capsule().strokeBorder(Rv.controlStroke, lineWidth: 1))
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .padding(.vertical, RvSpace.xs).padding(.horizontal, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tourSpot(spots[i])
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.horizontal, 2)
        .overlay(Capsule().strokeBorder(Rv.hairline12, lineWidth: 1))
    }
}

/// Small filled tag (Android Chip): Surface 3, 28 tall, Caption.
struct RvSmallChip: View {
    let text: String
    var body: some View {
        Text(text).rvStyle(RvType.caption).foregroundStyle(Rv.text).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Rv.surface3))
    }
}

// MARK: - Shop pieces (2b)

/// Price in the Price style with an optional struck compare-at price (Mono S, dim).
struct RvPrice: View {
    let amount: Int
    var compareAt: Int? = nil
    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: RvSpace.s) {
            Text(Fmt.rupees(amount)).rvStyle(RvType.price).foregroundStyle(Rv.text)
            if let was = compareAt, was > amount {
                Text(Fmt.rupees(was)).rvStyle(RvType.monoS).strikethrough().foregroundStyle(Rv.textDim)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Fmt.rupees(amount) + (compareAt.flatMap { $0 > amount ? ", was \(Fmt.rupees($0))" : nil } ?? ""))
    }
}

/// Selectable chip: 36 visible, 48 touch. Selected is a bone fill with ink text; otherwise a 14% ring and
/// muted text. Never red.
struct RvSelectChip: View {
    let text: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button {
            if !selected { UISelectionFeedbackGenerator().selectionChanged() }
            action()
        } label: {
            Text(text).rvStyle(selected ? RvType.labelStrong : RvType.label)
                .foregroundStyle(selected ? Rv.ink : Rv.textMuted).lineLimit(1)
                .padding(.horizontal, RvSpace.l).frame(height: 36)
                .background(Capsule().fill(selected ? Rv.bone : .clear))
                .overlay(Capsule().strokeBorder(selected ? .clear : Rv.hairline14, lineWidth: 1))
                .frame(minHeight: RvSpace.touch).contentShape(Rectangle())
        }
        .buttonStyle(RvPressStyle(scale: 0.96))
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// Product card (2b): a 4:5 photo with a 12% ring and radius 24, an optional tag and save circle,
/// then the name (Label 600) and the price in muted with a struck compare-at price.
struct RvProductCard<Photo: View>: View {
    let name: String
    let price: Int
    var compareAt: Int? = nil
    var tag: String? = nil
    var isSaved: Bool? = nil
    var onToggleSave: (() -> Void)? = nil
    /// The app tour is about this heart.
    var heartSpot: TourSpot? = nil
    let onOpen: () -> Void
    @ViewBuilder let photo: () -> Photo

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        VStack(alignment: .leading, spacing: RvSpace.xs) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: RvSpace.xs) {
                    Color.clear.aspectRatio(0.8, contentMode: .fit)
                        .overlay { photo() }
                        .background(Rv.surface)
                        .clipShape(shape)
                        .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1))
                        .overlay(alignment: .topLeading) {
                            if let tag {
                                Text(tag).rvStyle(RvType.captionStrong).foregroundStyle(Rv.text)
                                    .padding(.horizontal, RvSpace.s).frame(height: 24)
                                    .background(Capsule().fill(.black.opacity(0.6)))
                                    .padding(RvSpace.s)
                            }
                        }
                    Text(name).rvStyle(RvType.labelStrong).foregroundStyle(Rv.text).lineLimit(1)
                        .padding(.top, RvSpace.xs)
                    HStack(spacing: 6) {
                        Text(Fmt.rupees(price)).rvStyle(RvType.label).monospacedDigit().foregroundStyle(Rv.textMuted)
                        if let was = compareAt, was > price {
                            Text(Fmt.rupees(was)).rvStyle(RvType.monoS).strikethrough().foregroundStyle(Rv.textDim)
                                .accessibilityLabel("was \(Fmt.rupees(was))")
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RvPressStyle(scale: 0.985))
            .accessibilityHint("Opens \(name)")
        }
        .overlay(alignment: .topTrailing) {
            if let isSaved, let onToggleSave {
                Button(action: onToggleSave) {
                    Image(systemName: isSaved ? "heart.fill" : "heart").font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Rv.text)
                        .frame(width: 36, height: 36).background(Circle().fill(.black.opacity(0.6)))
                        .frame(width: 48, height: 48).contentShape(Rectangle())
                        .tourSpot(heartSpot)
                }
                .buttonStyle(RvPressStyle(scale: 0.94))
                .accessibilityLabel(isSaved ? "Remove \(name) from wishlist" : "Add \(name) to wishlist")
            }
        }
    }
}

// MARK: - Formatting (Android Fmt)

enum Fmt {
    /// Words kept in capitals when shouting text is calmed down.
    private static let keepCaps: Set<String> = ["QR", "DJ", "DJS", "UPI", "OTP", "GST", "ID", "PIN", "RAVERS.IN", "RAVERS", "UPI.", "OK", "FAQ", "FAQS", "VIP", "GA", "EDM", "B2B", "UTR", "IFSC", "PAN", "SOS", "BLE", "AM", "PM", "INR", "GPS", "URL", "MC", "AV", "RSVP"]

    /// Shouting text ("SHOW QR", "ADD TO VAULT") in sentence case ("Show QR", "Add to vault"); anything
    /// with a lower-case letter is left as written.
    static func calmCaps(_ text: String) -> String {
        guard text.contains(where: \.isLetter), !text.contains(where: \.isLowercase) else { return text }
        var first = true
        return text.split(separator: " ", omittingEmptySubsequences: false).map { raw -> String in
            let w = String(raw)
            let core = w.trimmingCharacters(in: CharacterSet.letters.inverted)
            defer { if !core.isEmpty { first = false } }
            if core.isEmpty || keepCaps.contains(core) || core.count == 1 && !first { return w }
            let lower = w.lowercased()
            guard first, let i = lower.firstIndex(where: \.isLetter) else { return lower }
            return lower.replacingCharacters(in: i...i, with: String(lower[i]).uppercased())
        }.joined(separator: " ")
    }

    private static let titleSmallWords: Set<String> = ["a", "an", "and", "as", "at", "but", "by", "for", "in", "nor", "of", "on", "or", "the", "to"]

    /// Title case for display ("Nothing in your cart yet" -> "Nothing in Your Cart Yet"): small words stay
    /// lower case in the middle; words that already hold a capital are kept.
    static func titleCase(_ text: String) -> String {
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        let filled = words.indices.filter { !words[$0].isEmpty }
        return words.enumerated().map { i, w in
            guard let first = w.first, first.isLowercase, !w.contains(where: \.isUppercase) else { return w }
            let edge = i == filled.first || i == filled.last
            if !edge && titleSmallWords.contains(w.lowercased()) { return w }
            return first.uppercased() + w.dropFirst()
        }.joined(separator: " ")
    }

    private static let indian: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_IN")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()
    static func number(_ n: Int) -> String { indian.string(from: NSNumber(value: n)) ?? "\(n)" }
    /// "₹1,23,456"; negatives read "-₹500" like Android.
    static func rupees(_ n: Int) -> String { (n < 0 ? "-₹" : "₹") + number(abs(n)) }

    private static let badgeFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_IN"); f.dateFormat = "EEE, d MMM · h:mm a"; return f
    }()
    /// "SAT, 28 NOV · 9:00 PM"
    static func dateBadge(_ d: Date) -> String { badgeFormatter.string(from: d).uppercased() }
}


// MARK: - 2b flat surfaces

extension View {
    /// 2b has no glass: where older screens asked for glass they get a flat Surface 1 fill and a 10% ring.
    func rvFlatGlass<S: InsettableShape>(_ glass: Glass? = nil, in shape: S) -> some View {
        background(shape.fill(Rv.surface1)).overlay(shape.strokeBorder(Rv.hairline10, lineWidth: 1))
    }
    func rvFlatGlass(_ glass: Glass? = nil) -> some View { rvFlatGlass(glass, in: Capsule()) }
}

extension View {
    /// Selected: Surface 3 with a bone ring (2b, never red); otherwise the flat outlined surface.
    func rvSelectSurface<S: InsettableShape>(_ selected: Bool, in shape: S) -> some View {
        background(shape.fill(selected ? Rv.surface3 : Rv.surface1))
            .overlay(shape.strokeBorder(selected ? Rv.bone : Rv.hairline10, lineWidth: 1))
    }
    /// The red action fill (send, confirm) when `on`, else the flat surface.
    func rvRedFill<S: InsettableShape>(_ on: Bool = true, in shape: S) -> some View {
        background(shape.fill(on ? Rv.buttonRed : Rv.surface1))
            .overlay(shape.strokeBorder(on ? Color.clear : Rv.hairline10, lineWidth: 1))
    }
}
