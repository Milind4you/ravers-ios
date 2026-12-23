//
//  VaultTickets2b.swift
//  The pass tickets in direction 2b (Android Cards.kt RvPassTicketCard / RvDoorTicket and the
//  Vault's DoorPassScreen): bone tickets with cut corners, and the full-screen door pass.
//

import SwiftUI
import UIKit

/// A rectangle with its four corners cut at 45° (Android CutCornerShape).
struct CutCornerShape: Shape {
    var cut: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + cut, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - cut, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + cut))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cut))
        p.addLine(to: CGPoint(x: r.maxX - cut, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + cut, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - cut))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + cut))
        p.closeSubpath()
        return p
    }
}

/// A QR code on white, sized by its container.
private struct QrSquare: View {
    let content: String
    let label: String
    var body: some View {
        Group {
            if let image = TokenQRCode.image(content) {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
            } else {
                Image(systemName: "qrcode").resizable().scaledToFit().foregroundStyle(.black)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement().accessibilityLabel(label)
    }
}

/// Pass ticket for the Vault list: bone fill, cut corners 12, ink text. Left: date line, title (uppercase),
/// detail ("Front Pit · admits 3") and a status line in words; right: a 96-wide QR column behind a dashed line.
struct RvPassTicketCard: View {
    let dateLabel: String
    let title: String
    let detail: String
    var qrContent: String? = nil
    var statusLabel: String? = nil
    var onClick: (() -> Void)? = nil

    var body: some View {
        let shape = CutCornerShape(cut: RvRadius.ticketS)
        let card = HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: RvSpace.xs) {
                Text(dateLabel).rvStyle(RvType.captionStrong).foregroundStyle(Rv.ink2).lineLimit(1)
                Text(title.uppercased()).rvStyle(RvType.ticketAdmits).foregroundStyle(Rv.ink).lineLimit(2)
                Text(detail).rvStyle(RvType.label).foregroundStyle(Rv.ink2).lineLimit(1)
                if let statusLabel { Text(statusLabel).rvStyle(RvType.captionStrong).foregroundStyle(Rv.ink2) }
            }
            .padding(RvSpace.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let qrContent {
                QrSquare(content: qrContent, label: "QR code for \(title)")
                    .padding(RvSpace.m)
                    .frame(width: 96)
                    .frame(maxHeight: .infinity)
                    .overlay(alignment: .leading) {
                        Line().stroke(Rv.ink.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])).frame(width: 1.5)
                    }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(shape.fill(Rv.bone))
        .clipShape(shape)

        if let onClick {
            Button(action: onClick) { card.contentShape(shape) }
                .buttonStyle(RvPressStyle(scale: 0.985))
                .accessibilityHint("Shows the pass QR")
        } else {
            card
        }
    }

    private struct Line: Shape {
        func path(in r: CGRect) -> Path { var p = Path(); p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); return p }
    }
}

/// One cell of the door ticket footer.
struct DoorTicketCell: Identifiable {
    let label: String
    let value: String
    var display = false
    var id: String { label }
}

/// Full-screen door pass ticket: bone, cut corners 16. Title (uppercase), meta line, a dashed tear line with
/// two punch-outs, the QR full width, then a footer of cells split by hairlines.
struct RvDoorTicket: View {
    let title: String
    let meta: String
    let qrContent: String
    let cells: [DoorTicketCell]
    var qrLabel = "Entry QR code"

    var body: some View {
        let punch: CGFloat = 22
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased()).rvStyle(RvType.ticketTitle).foregroundStyle(Rv.ink).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Text(meta).rvStyle(RvType.label).foregroundStyle(Rv.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, RvSpace.l)

            Canvas { ctx, size in
                let y = size.height / 2, r = punch / 2
                var line = Path()
                line.move(to: CGPoint(x: r + 6, y: y)); line.addLine(to: CGPoint(x: size.width - r - 6, y: y))
                ctx.stroke(line, with: .color(Rv.ink.opacity(0.25)), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                ctx.blendMode = .destinationOut
                ctx.fill(Path(ellipseIn: CGRect(x: -r, y: y - r, width: punch, height: punch)), with: .color(.black))
                ctx.fill(Path(ellipseIn: CGRect(x: size.width - r, y: y - r, width: punch, height: punch)), with: .color(.black))
            }
            .frame(height: punch)

            QrSquare(content: qrContent, label: qrLabel).padding(22)

            if !cells.isEmpty {
                Rectangle().fill(Rv.ink.opacity(0.14)).frame(height: 1)
                HStack(spacing: 0) {
                    ForEach(Array(cells.enumerated()), id: \.element.id) { i, cell in
                        if i > 0 { Rectangle().fill(Rv.ink.opacity(0.14)).frame(width: 1) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cell.label).rvStyle(RvType.captionStrong).foregroundStyle(Rv.ink2).lineLimit(1)
                            Text(cell.display ? cell.value.uppercased() : cell.value)
                                .rvStyle(cell.display ? RvType.ticketTitle : RvType.bodyStrong)
                                .foregroundStyle(Rv.ink).lineLimit(cell.display ? 1 : 2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.m)
                        .accessibilityElement(children: .combine)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(Rv.bone)
        .compositingGroup()
        .clipShape(CutCornerShape(cut: RvRadius.ticketL))
    }
}

// MARK: - Pass wording (Android VaultView)

extension Ticket {
    /// Why a pass's QR can't be used at the door yet, or nil when it's valid.
    var doorNote: String? {
        if isActive { return nil }
        if status == "Used" { return "Checked in. This pass has been used at the door" }
        return "\(statusLabel). Not valid for entry"
    }
    /// What the QR encodes: the booking code, else the booking id.
    var qrPayload: String { code ?? id }
}

extension Event {
    /// "Warehouse 7, Peenya" style place: the city only when the venue doesn't already name it.
    var placeLine: String {
        let c = city.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty, !venue.localizedCaseInsensitiveContains(c) else { return venue }
        return venue.isEmpty ? c : "\(venue), \(c)"
    }
}

// MARK: - Door pass (full screen)

/// Full-screen door pass: Close on the left, "Pass 1 of 2" and dots on the right, then the bone door ticket.
/// Swipe between passes. Keeps the screen awake at full brightness while open; works offline.
struct DoorPassScreen: View {
    let tickets: [Ticket]
    @State var selectedID: String
    let onClose: () -> Void
    @State private var savedBrightness: CGFloat?

    private var index: Int { tickets.firstIndex { $0.id == selectedID } ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CircleIconButton("xmark", label: "Close pass", action: onClose).tourSpot(.closeQr)
                Spacer()
                if !tickets.isEmpty {
                    Text("Pass \(index + 1) of \(tickets.count)").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                    if tickets.count > 1 {
                        HStack(spacing: RvSpace.xs) {
                            ForEach(0..<min(tickets.count, 8), id: \.self) { i in
                                Circle().fill(i == index ? Rv.bone : Rv.bone.opacity(0.3)).frame(width: 6, height: 6)
                            }
                        }
                        .padding(.leading, RvSpace.s)
                        .accessibilityHidden(true)
                    }
                }
            }
            .padding(.leading, RvSpace.s).padding(.trailing, RvSpace.gutter)

            TabView(selection: $selectedID) {
                ForEach(tickets) { ticket in
                    ScrollView {
                        page(ticket).padding(.horizontal, RvSpace.xl).padding(.top, RvSpace.l).padding(.bottom, RvSpace.xl)
                    }
                    .tag(ticket.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(Rv.background.ignoresSafeArea())
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen {
                savedBrightness = screen.brightness
                screen.brightness = 1
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            if let savedBrightness, let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen {
                screen.brightness = savedBrightness
            }
        }
    }

    private func page(_ ticket: Ticket) -> some View {
        let event = ticket.event
        let cancelled = LiveParties.shared.isCancelled(event.id)
        let note = ticket.doorNote ?? (cancelled ? "This party is cancelled. Not valid for entry" : nil)
        let day = { let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f.string(from: event.date) }()
        let doors = Fmt.partyDate(event.date).components(separatedBy: " · ").last ?? ""
        return VStack(alignment: .leading, spacing: RvSpace.l) {
            RvDoorTicket(
                title: Fmt.displayName(event.name),
                meta: "\(day) · Doors \(doors) · \(event.venue)",
                qrContent: ticket.qrPayload,
                cells: [
                    DoorTicketCell(label: "Admits", value: "\(ticket.quantity)", display: true),
                    DoorTicketCell(label: "Tier", value: ticket.tier.name),
                    DoorTicketCell(label: "Entry", value: note == nil ? "Valid" : ticket.isActive ? "Cancelled" : ticket.statusLabel),
                ],
                qrLabel: note == nil ? "Entry QR code for \(event.name)" : "Entry QR code for \(event.name), not valid for entry yet"
            )
            .opacity(note == nil ? 1 : 0.5)
            if let note {
                HStack(alignment: .top, spacing: RvSpace.s) {
                    Image(systemName: "info.circle").font(.system(size: 15)).foregroundStyle(Rv.textMuted)
                    Text(note).rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
