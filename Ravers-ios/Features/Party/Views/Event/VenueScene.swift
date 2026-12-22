//
//  VenueScene.swift
//  The venue as one three.js scene (Android VenueScene.kt): the same page and script, bundled in Resources/Venue.
//  Both files are copies of Android's assets/venue; their source is in the Android project's /venue3d.
//  The overview is the map; tapping a zone flies the camera to where that ticket stands. The scene reports the
//  zone it is showing through `RaversBridge.onZone` ("" = whole venue).
//

import SwiftUI
import WebKit

/// What the scene is given, as the JSON it reads. Pure, so it can be tested without a web view.
enum VenueSceneData {
    struct Offer: Encodable, Equatable {
        var price: String
        var left: Int?
        enum CodingKeys: String, CodingKey { case price, left }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(price, forKey: .price)
            try c.encode(left, forKey: .left)
        }
    }

    /// The cheapest open pass of each zone, at the price a raver pays, and how many are left in the zone.
    static func offers(_ plan: VenuePlan, _ passes: [Pass]) -> [String: Offer] {
        Dictionary(grouping: passes) { plan.zoneFor($0).id }.compactMapValues { list in
            guard let price = list.filter({ ($0.remaining ?? 1) > 0 }).map(\.price).min() else { return nil }
            let left = list.contains { $0.remaining == nil } ? nil : list.reduce(0) { $0 + ($1.remaining ?? 0) }
            return Offer(price: Fmt.rupees(PassGst.withGst(price)), left: left)
        }
    }

    /// The scene's look for a party. Only VOID FREQUENCY has its own for now.
    static func theme(id: String, name: String, artists: [String]) -> String? {
        guard id == "evt-void-frequency" else { return nil }
        struct Theme: Encodable { let id: String, title: String, artists: [String] }
        var seen = Set<String>()
        let solo = artists.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.lowercased().contains(" b2b ") }
            .map { $0.uppercased() }.filter { seen.insert($0).inserted }
        return json(Theme(id: "void", title: name.trimmingCharacters(in: .whitespaces).isEmpty ? "VOID FREQUENCY" : name, artists: solo))
    }

    static func json(_ value: some Encodable) -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "null"
    }

    /// `name("a", null)`: every argument is a quoted script string, so nothing in it can run.
    static func call(_ name: String, _ args: [String?]) -> String {
        "RaversVenue.\(name)(\(args.map { arg in arg.map { json($0) } ?? "null" }.joined(separator: ", ")))"
    }
}

/// The scene in its frame on the page.
struct VenueScene: View {
    let plan: VenuePlan
    var offers: [String: VenueSceneData.Offer] = [:]
    /// nil or "" = the whole venue.
    let selectedZoneID: String?
    var heldZoneID: String?
    var theme: String?
    let onSelect: (String) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        VenueWebView(plan: VenueSceneData.json(plan), offers: VenueSceneData.json(offers), held: heldZoneID,
                     theme: theme, selected: selectedZoneID ?? "", onSelect: onSelect)
            .aspectRatio(0.86, contentMode: .fit)
            .background(.black)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1).allowsHitTesting(false))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("3D venue")
            .accessibilityValue(plan.zone(selectedZoneID).map { "View from \($0.title)" } ?? "Whole venue")
            .accessibilityHint("Swipe up or down to move between zones")
            .accessibilityAdjustableAction { step in
                let stops = [""] + plan.zones.map(\.id)
                let now = stops.firstIndex(of: selectedZoneID ?? "") ?? 0
                switch step {
                case .increment: onSelect(stops[(now + 1) % stops.count])
                case .decrement: onSelect(stops[(now + stops.count - 1) % stops.count])
                @unknown default: break
                }
            }
    }
}

private struct VenueWebView: UIViewRepresentable {
    let plan: String
    let offers: String
    let held: String?
    let theme: String?
    let selected: String
    let onSelect: (String) -> Void

    private static let bridge = """
    window.RaversBridge = {
      onReady: () => webkit.messageHandlers.ravers.postMessage({ ready: true }),
      onZone: (id) => webkit.messageHandlers.ravers.postMessage({ zone: String(id) })
    };
    """

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(
            WKUserScript(source: Self.bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(context.coordinator, name: "ravers")
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = context.coordinator
        context.coordinator.web = web
        // Sideways drags and pinches belong to the scene; a vertical swipe still scrolls the page.
        let guardPan = UIPanGestureRecognizer(target: nil, action: nil)
        guardPan.cancelsTouchesInView = false
        guardPan.delegate = context.coordinator
        web.addGestureRecognizer(guardPan)
        context.coordinator.guardPan = guardPan
        context.coordinator.open()
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) { context.coordinator.update(self) }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "ravers")
        web.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, UIGestureRecognizerDelegate {
        private var now: VenueWebView
        weak var web: WKWebView?
        weak var guardPan: UIPanGestureRecognizer?
        private var ready = false
        /// The zone the scene last reported, so echoing it back doesn't restart the camera flight.
        private var shown = ""

        init(_ view: VenueWebView) { now = view }

        func open() {
            ready = false
            guard let page = Bundle.main.url(forResource: "venue", withExtension: "html") else { return }
            web?.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }

        func update(_ next: VenueWebView) {
            let old = now
            now = next
            guard ready else { return }
            // Plan or prices changed (say in the editor): rebuild the room, keeping the view.
            if (old.plan, old.offers, old.held, old.theme) != (next.plan, next.offers, next.held, next.theme) { load() }
            // A zone picked outside the scene: fly there.
            if next.selected != shown {
                shown = next.selected
                run(VenueSceneData.call("select", [shown]))
            }
        }

        private func load() {
            run(VenueSceneData.call("load", [now.plan, now.offers, now.held, shown, now.theme]))
        }

        private func run(_ script: String) { web?.evaluateJavaScript(script) { _, _ in } }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            if body["ready"] != nil {
                ready = true
                shown = now.selected
                load()
            } else if let zone = body["zone"] as? String {
                shown = zone
                if zone != now.selected { now.onSelect(zone) }
            }
        }

        /// iOS drops a web page it needs the memory of: start the scene again.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { open() }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard g === guardPan, let pan = guardPan else { return true }
            if pan.numberOfTouches > 1 { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard g === guardPan, let web, let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return !scroll.isDescendant(of: web)
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard let web, let view = other.view else { return false }
            return view.isDescendant(of: web)
        }
    }
}
