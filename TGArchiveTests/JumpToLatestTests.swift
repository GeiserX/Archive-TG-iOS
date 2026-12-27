import SwiftUI
import Testing
import UIKit
@testable import TGArchive

/// The way to the newest message is there by distance, not only while newer pages are missing.
@MainActor
@Suite("Jump to latest", .serialized)
struct JumpToLatestTests {
    private static let label = String(localized: "chat.jumpToLatest")

    private static func end(of scroll: UIScrollView) -> CGFloat {
        max(-scroll.adjustedContentInset.top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
    }

    /// What a failure needs to tell a thread that went back from a button that did not come.
    private static func place(_ scroll: UIScrollView, in screen: HostedScreen) -> String {
        "offset \(scroll.contentOffset.y) of \(end(of: scroll)), \(screen.views(UIScrollView.self).first === scroll ? "the same" : "a new") scroll view"
    }

    private func open(_ count: Int) async throws -> (HostedScreen, UIScrollView, MockServer) {
        let server = MockServer { request in
            guard request.path == "/api/chats/r/messages" else { return .init(status: 404) }
            let before = request.query["before_id"].flatMap { Int($0) } ?? count + 1
            return .json("[" + (1...count).filter { $0 < before }.suffix(50).reversed().map {
                #"{"id": \#($0), "date": "2026-02-01T10:\#(String(format: "%02d", $0)):00Z", "sender_id": 1, "is_outgoing": \#($0.isMultiple(of: 2)), "text": "Message \#($0)."}"#
            }.joined(separator: ",") + "]")
        }
        let client = APIClient(server: server.address, cookie: nil, configuration: MockServer.configuration(), cache: MockServer.cache())
        let session = Session(stored: StoredSession(server: server.address, cookie: nil, cookieExpires: nil, username: nil,
                                                    role: .anonymous, noDownload: false), client: client)
        let screen = try HostedScreen(NavigationStack { ChatView(session: session, ref: "r", title: "Long") }
            .environment(FakeArchive.store(vault: MemoryVault())))
        // A new scroll view, or a placement still on its way, would take back what the test scrolls.
        var last: UIScrollView?
        #expect(await screen.waitUntilItStays {
            guard $0.element({ $0.hasPrefix("Message \(count).") }) != nil, let scroll = $0.views(UIScrollView.self).first else { return false }
            defer { last = scroll }
            return scroll === last && scroll.contentOffset.y >= Self.end(of: scroll) - 9
        }, "the thread does not come to rest at its newest message")
        return (screen, try #require(screen.views(UIScrollView.self).first), server)
    }

    @Test("It shows more than a screen from the end, as an element of its own, and goes back without a new page")
    func byDistance() async throws {
        let (screen, scroll, server) = try await open(49)
        #expect(screen.element(Self.label) == nil, "it shows at the end")
        #expect(await screen.scroll(scroll, until: { _ in true }) { Self.end(of: scroll) - scroll.bounds.height * 0.5 })
        try await Task.sleep(for: .milliseconds(300))
        #expect(screen.element(Self.label) == nil, "it shows half a screen from the end")
        #expect(await screen.scroll(scroll, until: { $0.element(Self.label) != nil }) { Self.end(of: scroll) - scroll.bounds.height * 1.3 },
                "it does not show: \(Self.place(scroll, in: screen))")
        let asked = server.requests(to: "/api/chats/r/messages").count
        #expect(try #require(screen.element(Self.label)).accessibilityActivate())
        #expect(await screen.wait { $0.element(Self.label) == nil }, "it did not go to the end")
        #expect(await screen.wait { $0.element { $0.hasPrefix("Message 49.") } != nil })
        #expect(server.requests(to: "/api/chats/r/messages").count == asked)
    }

    @Test("It goes away at the end after a single move, after a page, a turn and a jump, and comes back above it")
    func goesAway() async throws {
        let (screen, first, _) = try await open(59)
        var scroll = first
        func goUp(screens: CGFloat = 1.3) async {
            #expect(await screen.scroll(scroll, until: { $0.element(Self.label) != nil }) { Self.end(of: scroll) - scroll.bounds.height * screens },
                    "it does not show: \(Self.place(scroll, in: screen))")
        }
        // From just above the place where it shows, in one move. None follows, so the last report has to be right.
        func goToTheEnd(_ when: String) async {
            await goUp()
            scroll.setContentOffset(CGPoint(x: 0, y: Self.end(of: scroll)), animated: false)
            #expect(await screen.waitUntilItStays(for: .milliseconds(300)) { $0.element(Self.label) == nil },
                    "it stays at the end \(when): \(Self.place(scroll, in: screen))")
        }
        func turn() async throws {
            let old = scroll
            screen.window.frame.size = CGSize(width: screen.window.frame.height, height: screen.window.frame.width)
            screen.window.layoutIfNeeded()
            #expect(await screen.wait { $0.views(UIScrollView.self).first.map { $0 !== old } ?? false }, "no new scroll view")
            scroll = try #require(screen.views(UIScrollView.self).first)
        }

        await goToTheEnd("after a scroll")
        let height = scroll.contentSize.height

        // The first nine messages come with the page above, once the thread rests. The app then puts the thread back for a
        // moment, which only a finger stops.
        #expect(await screen.scroll(scroll, until: { _ in true }) { -scroll.adjustedContentInset.top })
        #expect(await screen.waitUntilItStays { _ in scroll.contentSize.height > height + 300 }, "the page above did not come")
        #expect(screen.element(Self.label) != nil, "it is not there at the top")
        await goToTheEnd("after a page")

        try await turn()
        #expect(await screen.waitUntilItStays(for: .seconds(1.5)) { $0.element(Self.label) == nil }, "a turn at the end brings it")
        // Far enough up for the upright screen too, which is more than twice as high.
        await goUp(screens: 4)
        try await turn()
        #expect(await screen.waitUntilItStays(for: .seconds(1.5)) { $0.element(Self.label) != nil }, "a turn above the end takes it away")

        #expect(try #require(screen.element(Self.label)).accessibilityActivate())
        #expect(await screen.waitUntilItStays { $0.element(Self.label) == nil }, "it stays after a jump")
    }

    @Test("It is round, and stands beside the words and the time of every message, ours too")
    func besideTheWords() async throws {
        let (screen, scroll, _) = try await open(49)
        #expect(await screen.scroll(scroll, until: { $0.element(Self.label) != nil }) { Self.end(of: scroll) - scroll.bounds.height * 1.3 },
                "it does not show: \(Self.place(scroll, in: screen))")
        let button = try #require(screen.element(Self.label)).accessibilityFrame
        #expect(button.width == button.height && (44...48).contains(button.width), "it is \(button)")
        let words = screen.elements.filter { $0.accessibilityLabel?.hasPrefix("Message ") == true }.map(\.accessibilityFrame)
        #expect(words.count > 6)
        let end = try #require(words.map(\.maxX).max())
        #expect(end <= button.minX, "words end at \(end), under the button at \(button)")
    }

    @Test("A thread of one screen never has it")
    func shortThread() async throws {
        let (screen, _, _) = try await open(3)
        #expect(screen.element(Self.label) == nil)
    }
}
