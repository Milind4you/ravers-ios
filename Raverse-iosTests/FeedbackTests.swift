import Foundation
import Testing
@testable import Ravers_ios

/// Send feedback and the super admins' inbox. The same rules as Android FeedbackTest.
@MainActor struct FeedbackTests {
    private func decode<T: Decodable>(_ json: String) throws -> T { try JSONDecoder().decode(T.self, from: Data(json.utf8)) }
    private func reply(_ ok: Bool, _ code: String? = nil) throws -> RPCReply {
        try decode(code.map { "{\"ok\":\(ok),\"code\":\"\($0)\"}" } ?? "{\"ok\":\(ok)}")
    }
    private func item(_ id: String, _ status: String = "new") -> String {
        """
        {"id":"\(id)","category":"app","message":"Made up","rating":4,"status":"\(status)","reply":null,"replied_at":null,
         "created_at":"2026-12-23T10:00:00.123456+00:00","app_version":"1.0","device":"iPhone","user_id":"u","user_name":"Test Person",
         "user_email":"test@example.com","ticket_id":null,"ticket":null,"order_id":null,"order":null}
        """
    }
    private func inbox(new: Int, _ items: [String]) throws -> FeedbackInbox {
        try decode("{\"ok\":true,\"counts\":{\"new\":\(new),\"in_progress\":2,\"resolved\":3},\"items\":[\(items.joined(separator: ","))]}")
    }
    private func empty() throws -> FeedbackMine { try decode("{\"ok\":true,\"items\":[]}") }

    @MainActor private final class Calls { var sent: [FeedbackDraft] = []; var updates: [(String, String, String?)] = []; var asked: [String] = [] }

    // MARK: Sending

    @Test func asksForATopicAndARealMessage() async throws {
        let calls = Calls(), ok = try reply(true), none = try empty()
        let s = FeedbackStore(send: { calls.sent.append($0); return ok }, load: { none })
        #expect(await s.submit() == false)
        #expect(s.problem == "Pick a topic first.")
        s.topic = .app
        s.message = "  hey "
        #expect(await s.submit() == false)
        #expect(s.problem == "Write at least 5 characters.")
        s.message = String(repeating: "a", count: 2001)
        #expect(await s.submit() == false)
        #expect(s.problem == "Keep it under 2,000 characters.")
        #expect(calls.sent.isEmpty)
    }

    @Test func sendsTheTrimmedMessageAndClearsTheForm() async throws {
        let calls = Calls(), ok = try reply(true), none = try empty()
        let s = FeedbackStore(send: { calls.sent.append($0); return ok }, load: { none })
        s.topic = .party; s.rating = 5; s.message = "  Great lights  "
        #expect(await s.submit())
        #expect(calls.sent.first?.p_message == "Great lights")
        #expect(calls.sent.first?.p_category == "party")
        #expect(calls.sent.first?.p_rating == 5)
        #expect((calls.sent.first?.p_app_version.count ?? 99) <= 40 && (calls.sent.first?.p_device.count ?? 99) <= 80)
        #expect(s.message.isEmpty && s.topic == nil && s.rating == nil && s.problem == nil)
    }

    @Test func keepsTheMessageWhenItCannotBeSent() async throws {
        let limited = try reply(false, "RATE_LIMITED"), none = try empty()
        let s = FeedbackStore(send: { _ in limited }, load: { none })
        s.topic = .app; s.message = "Hello there"
        #expect(await s.submit() == false)
        #expect(s.message == "Hello there")
        #expect(s.problem == "You've sent 10 messages today. Try again tomorrow.")
        let off = FeedbackStore(send: { _ in throw URLError(.notConnectedToInternet) }, load: { none })
        off.topic = .app; off.message = "Hello there"
        #expect(await off.submit() == false)
        #expect(off.message == "Hello there" && off.problem == "Couldn't send it. Check your connection and try again.")
    }

    @Test func aFailedRefreshKeepsPastFeedback() async throws {
        let list: FeedbackMine = try decode("{\"ok\":true,\"items\":[\(item("a"))]}")
        var fail = false
        let ok = try reply(true)
        let s = FeedbackStore(send: { _ in ok }, load: { if fail { throw URLError(.timedOut) }; return list })
        await s.loadMine()
        #expect(s.mine?.count == 1)
        fail = true
        await s.loadMine()
        #expect(s.mine?.count == 1 && s.loadProblem != nil)
    }

    // MARK: Inbox

    @Test func inboxLoadsOneListAndTheCounts() async throws {
        let calls = Calls(), list = try inbox(new: 1, [item("a")]), ok = try reply(true)
        let s = FeedbackInboxStore(load: { calls.asked.append($0); return list }, save: { _, _, _ in ok })
        await s.refresh()
        #expect(calls.asked == ["new"])
        #expect(s.newCount == 1 && s.items?.first?.userEmail == "test@example.com")
        s.status = .resolved
        #expect(s.items == nil)
        await s.refresh()
        #expect(calls.asked == ["new", "resolved"])
    }

    /// Somebody switches the list while the old one is still loading.
    @Test func aLateAnswerForAnotherListIsDropped() async throws {
        let a = try inbox(new: 1, [item("old")]), b = try inbox(new: 1, [item("new", "resolved")]), ok = try reply(true)
        let s = FeedbackInboxStore(load: { status in
            if status == "new" { try await Task.sleep(for: .milliseconds(150)); return a }
            return b
        }, save: { _, _, _ in ok })
        async let slow: Void = s.refresh()
        try await Task.sleep(for: .milliseconds(30))
        s.status = .resolved
        await s.refresh()
        await slow
        #expect(s.items?.map(\.id) == ["new"])
    }

    @Test func aReplyMovesNewFeedbackToInProgress() async throws {
        let calls = Calls(), list = try inbox(new: 1, [item("a")]), ok = try reply(true)
        let s = FeedbackInboxStore(load: { _ in list }, save: { calls.updates.append(($0, $1, $2)); return ok })
        await s.refresh()
        let it = try #require(s.items?.first)
        #expect(await s.reply(to: it, "  Thanks! ") == nil)
        #expect(calls.updates.first?.1 == "in_progress" && calls.updates.first?.2 == "Thanks!")
        #expect(await s.move(it, to: .resolved) == nil)
        #expect(calls.updates.last?.1 == "resolved" && calls.updates.last?.2 == nil)
        #expect(await s.reply(to: it, "   ") == "Write a reply first.")
        #expect(calls.updates.count == 2)
    }

    @Test func aRefusedChangeSaysWhy() async throws {
        let list = try inbox(new: 1, [item("a")]), no = try reply(false, "NOT_ADMIN")
        let s = FeedbackInboxStore(load: { _ in list }, save: { _, _, _ in no })
        await s.refresh()
        #expect(await s.move(try #require(s.items?.first), to: .resolved) == "Only super admins can use the feedback inbox.")
    }

    @Test func theProfileRowSaysHowManyAreNew() {
        #expect(FeedbackInboxStore.rowLine(nil) == "What people told us")
        #expect(FeedbackInboxStore.rowLine(0) == "Nothing new")
        #expect(FeedbackInboxStore.rowLine(1) == "1 new message")
        #expect(FeedbackInboxStore.rowLine(4) == "4 new messages")
    }
}
