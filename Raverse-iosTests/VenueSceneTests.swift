import Foundation
import JavaScriptCore
import Testing
@testable import Ravers_ios

@MainActor
struct VenueSceneTests {
    private var plan: VenuePlan { .warehouseRoom }

    @Test func aPartyShowsOnlyItsOwnSavedRoom() throws {
        #expect(VenuePlanLoader.plan(from: Data(#"{"venue_plan":null,"passes":[]}"#.utf8)) == nil, "no invented room")
        let own = VenueSceneData.json(plan)
        let saved = Data(#"{"venue_plan":\#(own),"passes":[{"id":"vip","zone_id":"deck"},{"id":"ga"}]}"#.utf8)
        let loaded = try #require(VenuePlanLoader.plan(from: saved))
        #expect(loaded.zones.map(\.id) == ["pit", "floor", "deck"])
        #expect(loaded.zoneFor(Pass(id: "vip", name: "VIP", price: 1)).id == "deck")
        #expect(loaded.zoneFor(Pass(id: "ga", name: "GA", price: 1)).id == "floor", "a pass with no zone stands in the default one")
    }

    @Test func aZoneShowsItsCheapestOpenPassWithGst() {
        let passes = [
            Pass(id: "pit", name: "Pit", price: 100, remaining: 0),
            Pass(id: "p1", name: "Early", price: 899, remaining: 4),
            Pass(id: "p2", name: "Late", price: 1200, remaining: 6),
            Pass(id: "deck", name: "Deck", price: 2000),
        ]
        let offers = VenueSceneData.offers(plan, passes)
        #expect(offers["pit"] == nil, "sold out")
        #expect(offers["floor"] == .init(price: Fmt.rupees(1061), left: 10))
        #expect(offers["deck"]?.left == nil)
        #expect(VenueSceneData.json(offers["deck"]).contains(#""left":null"#))
    }

    @Test func theSceneGetsTextItCannotRun() throws {
        let nasty = #"a"); alert('x'); ("\u{2028}</script>"#
        let script = VenueSceneData.call("select", [nasty, nil])
        let js = try #require(JSContext())
        js.evaluateScript("var got; var RaversVenue = { select: (a, b) => { got = [a, b === null] } }; var alert = () => { got = 'ran' }")
        js.evaluateScript(script)
        #expect(js.objectForKeyedSubscript("got")?.toArray()?.first as? String == nasty)
        #expect(js.objectForKeyedSubscript("got")?.toArray()?.last as? Bool == true)
    }

    @Test func onlyVoidFrequencyHasItsOwnLook() throws {
        #expect(VenueSceneData.theme(id: "delhi-party-2026", name: "Delhi", artists: []) == nil)
        let t = try #require(VenueSceneData.theme(id: "evt-void-frequency", name: "Void Frequency", artists: ["Arka", "arka", "A b2b B", " "]))
        #expect(t == #"{"artists":["ARKA"],"id":"void","title":"Void Frequency"}"#)
    }

    @Test func zoneNamesReadCalmly() {
        #expect(plan.zones.map(\.title) == ["Front pit", "Main floor", "VIP deck"])
    }

    @Test func thePageAndItsScriptAreInTheApp() {
        #expect(Bundle.main.url(forResource: "venue", withExtension: "html") != nil)
        #expect(Bundle.main.url(forResource: "venue", withExtension: "js") != nil)
    }
}
