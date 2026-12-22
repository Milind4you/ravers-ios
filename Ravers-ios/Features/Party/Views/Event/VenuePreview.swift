//
//  VenuePreview.swift
//  "Venue map" (Android VenuePreview.kt): the room in 3D. Picking a zone stands you where that ticket stands and
//  shows the zone's fixed facts and its passes.
//

import SwiftUI

struct VenueSection<Chooser: View>: View {
    let plan: VenuePlan
    let passes: [Pass]
    let heldZoneID: String?
    /// nil or "" = the whole venue.
    let selectedZoneID: String?
    var theme: String?
    let onSelect: (String) -> Void
    /// The pass list of the zone being shown, with its Buy button.
    @ViewBuilder let chooser: ([Pass]) -> Chooser

    var body: some View {
        let zone = plan.zone(selectedZoneID)
        VStack(alignment: .leading, spacing: RvSpace.m) {
            SectionHeader("Venue map")
            Text(zone == nil ? "Tap a zone to stand there. Drag to turn the room, pinch to zoom."
                 : "Drag to look around. Tap your zone's floor to move.")
                .rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            VenueScene(plan: plan, offers: VenueSceneData.offers(plan, passes), selectedZoneID: selectedZoneID,
                       heldZoneID: heldZoneID, theme: theme, onSelect: onSelect)
            if let zone {
                let zonePasses = passes.filter { plan.zoneFor($0).id == zone.id }.sorted { $0.price < $1.price }
                VStack(alignment: .leading, spacing: RvSpace.m) {
                    ZoneFacts(zone: zone)
                    if zone.id == heldZoneID {
                        Text("Your pass stands here.").rvStyle(RvType.labelStrong).foregroundStyle(Rv.success)
                    }
                    if !zonePasses.isEmpty {
                        Text("Passes for \(zone.title)").rvStyle(RvType.title).foregroundStyle(Rv.text)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, RvSpace.s)
                        chooser(zonePasses)
                    }
                }
                .id(zone.id)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.22), value: selectedZoneID)
    }
}

// MARK: - Facts

private struct ZoneFacts: View {
    let zone: VenueZone
    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.s) {
            HStack(spacing: RvSpace.s) {
                FactTile(label: "To stage", value: zone.distanceLabel, accent: zone.color)
                FactTile(label: "View", value: zone.view.uppercased())
            }
            HStack(spacing: RvSpace.s) {
                FactTile(label: "Capacity", value: "\(zone.capacity)")
                FactTile(label: "Entry", value: zone.entry.uppercased())
            }
            HStack(spacing: RvSpace.s) {
                Rectangle().fill(zone.color).frame(width: 3, height: 16)
                Text("Includes: " + zone.includes.joined(separator: " · ")).rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct FactTile: View {
    let label: String
    let value: String
    var accent: Color = Rv.text
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.s)
        VStack(alignment: .leading, spacing: RvSpace.xs) {
            Eyebrow(label)
            Text(value).rvStyle(RvType.readoutM).foregroundStyle(accent).lineLimit(1)
        }
        .padding(RvSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Rv.surface))
        .clipShape(shape)
        .overlay(shape.stroke(Rv.hairline))
        .accessibilityElement(children: .combine)
    }
}
