import Foundation
import Testing
@testable import Ravers_ios

@MainActor
struct InviteAndModerationTests {
    @Test func inviteLinksGiveTheirCode() {
        #expect(GroupInvite.code(fromLink: "raverse://group/A1B2C3") == "A1B2C3")
        #expect(GroupInvite.code(fromLink: "RAVERSE://GROUP/a1b2c3") == "A1B2C3")
        #expect(GroupInvite.code(fromLink: "https://ravers.in/group/A1B2C3") == nil)
        #expect(GroupInvite.code(fromLink: "raverse://group/") == nil)
        #expect(GroupInvite.code(fromLink: "raverse://group/A1B2C3D") == nil)
        #expect(GroupInvite.code(fromLink: "raverse://group/ZZZZZZ") == nil)
        #expect(GroupInvite.code(fromLink: "raverse://payment-return?order_id=1") == nil)
    }

    @Test func linksWaitUntilTheAppPicksThemUp() throws {
        let links = DeepLinks()
        links.open(try #require(URL(string: "raverse://group/a1b2c3")))
        #expect(links.invite?.code == "A1B2C3")
        #expect(links.paymentReturns == 0)
        links.open(try #require(URL(string: "raverse://payment-return?order_id=1")))
        #expect(links.paymentReturns == 1)
        #expect(links.invite?.code == "A1B2C3")
    }

    @Test func moderationAnswersReadAsTheServerSendsThem() throws {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        #expect(try d.decode(CommunityResult.self, from: Data(#"{"ok":true,"hidden":true}"#.utf8)).hidden == true)
        #expect(try d.decode(CommunityResult.self, from: Data(#"{"ok":true,"moderator":false}"#.utf8)).moderator == false)
        let own = try d.decode(CommunityResult.self, from: Data(#"{"ok":false,"code":"OWN_POST"}"#.utf8))
        #expect(CommunityError.message(own) == "You can't report your own post.")
        let post = try d.decode(HiddenPost.self, from: Data(#"""
        {"id":"p","party_id":null,"party_name":null,"kind":"buzz","category":"general","body":"b","created_at":"2026-12-13T10:20:30+00:00",
         "author":{"id":"u","name":"N","avatar_path":null},"report_count":3,"reasons":[" spam ","  ","a","b","c","d","e"]}
        """#.utf8))
        #expect(post.partyName == nil)
        #expect(post.reportCount == 3)
        #expect(post.shownReasons == ["spam", "a", "b", "c", "d"])
    }
}
