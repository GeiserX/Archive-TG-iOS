import SwiftUI
import Testing
import UIKit
@testable import TGArchive

@MainActor
struct ThreadViewportTests {
    @Test func resizeKeepsTheSameScrollViewportUntilItRebuilds() async throws {
        let store = SessionStore()
        try await store.startDemo()
        guard case let .ready(session) = store.phase else {
            Issue.record("the demo did not open")
            return
        }

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let controller = UIViewController()
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        defer { window.isHidden = true }

        let host = UIHostingController(rootView: ChatView(session: session, ref: "C9uWzfb7MCkzaP28_9kOKA",
                                                         title: "Weekend Hikers").environment(store))
        controller.addChild(host)
        controller.view.addSubview(host.view)
        host.didMove(toParent: controller)
        let portrait = CGSize(width: 320, height: 540)
        let landscape = CGSize(width: 540, height: 320)
        host.view.frame.size = portrait
        window.isHidden = false

        let initial = try await waitForScrollView(in: host.view, size: portrait)

        // Lay out the new pane synchronously, before ThreadLayout's debounce can rebuild the scroll view.
        host.view.frame.size = landscape
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        #expect(initial.bounds.size == portrait, "the existing scroll view resized during the pane's layout pass")

        let replacement = try await waitForScrollView(in: host.view, size: landscape)
        #expect(replacement !== initial, "the settled size must get a new scroll view")
    }

    /// A thread whose newest message is much taller than the screen.
    private func openTall(_ anchor: Int? = nil) throws -> (HostedScreen, MockServer) {
        let lines = (1...240).map { "Line \($0)" }.joined(separator: "\\n")
        let server = MockServer { request in
            guard request.path == "/api/chats/r/messages" else { return .init(status: 404) }
            guard request.query["before_id"] == nil, request.query["after_id"] == nil else { return .json("[]") }
            return .json("[" + (1...20).reversed().map {
                #"{"id": \#($0), "date": "2026-02-01T10:\#($0 + 10):00Z", "sender_id": 1, "text": "\#($0 == 20 ? lines : "Short")"}"#
            }.joined(separator: ",") + "]")
        }
        let client = APIClient(server: server.address, cookie: nil, configuration: MockServer.configuration(), cache: MockServer.cache())
        let session = Session(stored: StoredSession(server: server.address, cookie: nil, cookieExpires: nil, username: nil,
                                                    role: .anonymous, noDownload: false), client: client)
        let screen = try HostedScreen(ChatView(session: session, ref: "r", title: "Tall", anchor: anchor)
            .environment(FakeArchive.store(vault: MemoryVault())))
        return (screen, server)
    }

    /// How far the middle of the tall message is from the middle of the thread. None while the thread is hidden, until its
    /// first placement is over.
    private func offset(in screen: HostedScreen) -> CGFloat? {
        guard let message = screen.element({ $0.contains("Line 120") }), let scroll = screen.views(UIScrollView.self).first
        else { return nil }
        return message.accessibilityFrame.midY - scroll.convert(scroll.bounds, to: nil).midY
    }

    /// Scrolls to the middle of the tall message, and turns the screen once the app has heard of it.
    private func turnInTheMiddle(_ screen: HostedScreen) async throws {
        // A scroll in the frame in which the thread shows can leave SwiftUI with the report from before it for good. A person
        // cannot scroll then: the thread takes no touches before.
        #expect(await screen.waitUntilItStays { offset(in: $0) != nil }, "the message does not show")
        let scroll = try #require(screen.views(UIScrollView.self).first)
        #expect(scroll.contentSize.height > 2 * scroll.bounds.height, "the message is not tall")
        // The app has heard of the scroll once it offers the way back to the newest message, as it does for a reader.
        #expect(await screen.scroll(scroll, until: { $0.element(String(localized: "chat.jumpToLatest")) != nil }) {
            offset(in: screen).map { scroll.contentOffset.y + $0 }
        }, "the app did not hear of a scroll to the middle")
        #expect(abs(offset(in: screen) ?? .infinity) <= 2, "the thread went back before the turn")

        screen.window.frame.size = CGSize(width: screen.window.frame.height, height: screen.window.frame.width)
        screen.window.layoutIfNeeded()
        #expect(await screen.wait { $0.views(UIScrollView.self).first.map { $0 !== scroll } ?? false }, "no new scroll view")
    }

    @Test("A reader in the middle of a tall newest message stays there on a turn, at a search hit too", arguments: [nil, 20])
    func resizeInsideATallNewestMessage(_ anchor: Int?) async throws {
        let (screen, server) = try openTall(anchor)
        defer { withExtendedLifetime(server) {} }
        try await turnInTheMiddle(screen)
        // The placement scrolls more than once, so the message has to stay there.
        let isKept = await screen.waitUntilItStays(for: .seconds(1.5)) { _ in abs(offset(in: screen) ?? .infinity) < 40 }
        #expect(isKept, "the reader lost the place, by \(offset(in: screen) ?? .infinity)")
    }

    /// A thread that fits on the upright screen and not on the turned one.
    @Test("A short chat keeps its newest message in view on each turn")
    func resizeAShortThread() async throws {
        let server = MockServer { request in
            guard request.path == "/api/chats/r/messages" else { return .init(status: 404) }
            return .json("[" + (1...12).reversed().map {
                #"{"id": \#($0), "date": "2026-02-01T10:\#($0 + 10):00Z", "sender_id": 1, "text": "Note \#($0 + 100)"}"#
            }.joined(separator: ",") + "]")
        }
        let client = APIClient(server: server.address, cookie: nil, configuration: MockServer.configuration(), cache: MockServer.cache())
        let session = Session(stored: StoredSession(server: server.address, cookie: nil, cookieExpires: nil, username: nil,
                                                    role: .anonymous, noDownload: false), client: client)
        let screen = try HostedScreen(NavigationStack { ChatView(session: session, ref: "r", title: "Short") }
            .environment(FakeArchive.store(vault: MemoryVault())))
        defer { withExtendedLifetime(server) {} }
        func newest() -> CGRect? { screen.element { $0.contains("Note 112") }?.accessibilityFrame }
        func isInView(_ screen: HostedScreen) -> Bool {
            newest().map { $0.maxY <= screen.window.frame.height + 1 && $0.minY > 0 } ?? false
        }
        #expect(await screen.waitUntilItStays(isInView))
        let thread = try #require(screen.views(UIScrollView.self).first)
        #expect(thread.contentSize.height < thread.bounds.height, "the thread does not fit upright")
        for turn in 1...4 {
            let before = screen.views(UIScrollView.self).first
            screen.window.frame.size = CGSize(width: screen.window.frame.height, height: screen.window.frame.width)
            screen.window.layoutIfNeeded()
            #expect(await screen.wait { $0.views(UIScrollView.self).first.map { $0 !== before } ?? false }, "no new scroll view")
            #expect(await screen.waitUntilItStays(for: .seconds(1.5), isInView),
                    "turn \(turn): the newest message is at \(String(describing: newest())) of \(screen.window.frame.height)")
        }
    }

    /// Rows that one scroll of a new scroll view does not reach: a photo of an album, which exists only once its row is
    /// drawn, and one that the stack looks for in the wrong place while it has not drawn the rows before it.
    @Test("A reader far up in the thread stays there on a turn", arguments: [
        ["That first one looks like a postcard", "A few shots from the ridge loop", "Trail report from Saturday"],
        ["Thanks for organising, that was a great day.", "Uploaded the route file to the shared folder."],
    ])
    func resizeFarUp(_ rows: [String]) async throws {
        let store = SessionStore()
        try await store.startDemo()
        guard case let .ready(session) = store.phase else {
            Issue.record("the demo did not open")
            return
        }
        let screen = try HostedScreen(NavigationStack {
            ChatView(session: session, ref: "C9uWzfb7MCkzaP28_9kOKA", title: "Weekend Hikers")
        }.environment(store))
        func middle(_ row: String) -> CGFloat? {
            screen.element { $0.contains(row) }.map { $0.accessibilityFrame.midY - screen.window.bounds.midY }
        }
        func scroll(by step: CGFloat, until isDone: () -> Bool) async throws {
            let scroll = try #require(screen.views(UIScrollView.self).first)
            #expect(await screen.wait { _ in
                if isDone() { return true }
                // At the top it rests, so that the page above can come in.
                let next = max(-scroll.adjustedContentInset.top, scroll.contentOffset.y + step)
                if next != scroll.contentOffset.y { scroll.setContentOffset(CGPoint(x: 0, y: next), animated: false) }
                return false
            }, "the test did not come to the row")
        }
        #expect(await screen.waitUntilItStays { _ in middle("Perfect, save me a seat") != nil }, "the thread does not show")
        // Into the page above, so that the thread is long, and back down to the row.
        try await scroll(by: -100) { middle("Lake loop at sunrise") != nil }
        try await scroll(by: 100) { middle(rows[0]).map { $0 < 100 } ?? false }
        let before = try #require(screen.views(UIScrollView.self).first)

        // The row kept can be a neighbour of the first one.
        screen.window.frame.size = CGSize(width: screen.window.frame.height, height: screen.window.frame.width)
        screen.window.layoutIfNeeded()
        #expect(await screen.wait { $0.views(UIScrollView.self).first.map { $0 !== before } ?? false }, "no new scroll view")
        let isKept = await screen.waitUntilItStays(for: .seconds(1.5)) { _ in
            rows.contains { abs(middle($0) ?? .infinity) < screen.window.bounds.height / 2 }
        }
        #expect(isKept, "the reader lost the place, and sees \(screen.elements.compactMap(\.accessibilityLabel).filter { middle($0).map { abs($0) < 200 } ?? false })")
    }

    /// A size that changes by less than a point starts the placement again, in the same scroll view.
    @Test("A reader who scrolls right after a turn is not pulled back", arguments: [false, true])
    func scrollRightAfterATurn(whileTheSizeSettles: Bool) async throws {
        let (screen, server) = try openTall()
        defer { withExtendedLifetime(server) {} }
        try await turnInTheMiddle(screen)
        #expect(await screen.wait { _ in abs(offset(in: screen) ?? .infinity) < 40 }, "the placement did not start")
        // What UIKit tells of a finger, which is down for some frames: SwiftUI leaves out one that goes in the frame it came.
        let scroll = try #require(screen.views(UIScrollView.self).first)
        scroll.delegate?.scrollViewWillBeginDragging?(scroll)
        for step in 0..<10 {
            scroll.setContentOffset(CGPoint(x: 0, y: scroll.contentOffset.y - 20), animated: false)
            try await Task.sleep(for: .milliseconds(20))
            if whileTheSizeSettles { screen.window.frame.size.height += step.isMultiple(of: 2) ? 0.7 : -0.7 }
        }
        scroll.delegate?.scrollViewDidEndDragging?(scroll, willDecelerate: false)
        #expect(screen.views(UIScrollView.self).first === scroll)
        let place = scroll.contentOffset.y
        let isKept = await screen.waitUntilItStays(for: .seconds(1.5)) { _ in abs(scroll.contentOffset.y - place) < 1 }
        #expect(isKept && abs(offset(in: screen) ?? .infinity) > 100, "it went from \(place) to \(scroll.contentOffset.y)")
    }

    private func waitForScrollView(in view: UIView, size: CGSize) async throws -> UIScrollView {
        _ = await poll(for: .seconds(5)) { scrollView(in: view)?.bounds.size == size }
        return try #require(scrollView(in: view).flatMap { $0.bounds.size == size ? $0 : nil },
                            "no thread scroll view reached size \(size)")
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }
}

@MainActor
@Suite("Older page pin")
struct OlderPagePinTests {
    private func row(_ message: Int, top: CGFloat = 80, height: CGFloat = 100) -> OlderPagePin.Row {
        .init(message: message, top: top, height: height, viewHeight: 700)
    }

    @Test("It holds the best row drawn now, and none as high as the view while another can do it")
    func choice() {
        let pin = OlderPagePin()
        pin.measure(1, at: row(1), layout: 0)
        pin.measure(2, at: row(2, height: 700.4), layout: 0)
        pin.hold([2, 1])
        #expect(pin.held?.message == 1, "a row as high as the view cannot go back to where it was")
        pin.measure(2, at: row(2), layout: 0)
        pin.hold([2, 1])
        #expect(pin.held?.message == 2)
        pin.measure(2, at: nil, layout: 0)
        pin.hold([2, 1])
        #expect(pin.held?.message == 1, "the row held is no longer drawn")
    }

    @Test("A row is back once its bottom is where it was, and one that is gone is not")
    func isBack() {
        let pin = OlderPagePin()
        #expect(!pin.isBack(row(1)))
        pin.measure(1, at: row(1, top: 120, height: 60), layout: 0)
        #expect(pin.isBack(row(1)))
        pin.measure(1, at: row(1, top: 120), layout: 0)
        #expect(!pin.isBack(row(1)))
    }

    @Test("A search hit holds the place while it is on screen, not when it is only still drawn")
    func hit() {
        let pin = OlderPagePin()
        pin.measure(1, at: row(1, top: 20), layout: 0)
        pin.measure(2, at: row(2, top: 300), layout: 0)
        pin.hold([2], hit: 1)
        #expect(pin.held?.message == 1)
        pin.measure(1, at: row(1, top: -140), layout: 0)
        pin.hold([2], hit: 1)
        #expect(pin.held?.message == 2, "a hit off the screen holds the place")
        pin.hold([2])
        #expect(pin.held?.message == 2)
    }

    @Test("With no candidate drawn it holds the row nearest the middle of the screen, and none off the screen")
    func withoutACandidate() {
        let pin = OlderPagePin()
        pin.measure(1, at: row(1, top: -140), layout: 0)
        pin.hold([9])
        #expect(pin.held == nil)
        for (message, top) in [(2, 20.0), (3, 340), (4, 600)] { pin.measure(message, at: row(message, top: top), layout: 0) }
        pin.hold([9])
        #expect(pin.held?.message == 3)
    }

    /// `ForEach` keeps the view of a row whose first message stays, and that view reports only the new last one.
    @Test("A row whose last message changes leaves nothing of the old one behind")
    func changedLastMessage() {
        let pin = OlderPagePin()
        // A page gives the album of message 1 its second photo.
        pin.measure(1, at: row(1, top: 300), layout: 0)
        pin.measure(1, at: row(2, top: -140), layout: 0)
        #expect(pin.row(1) == nil)
        pin.hold([9])
        #expect(pin.held == nil, "it holds a row that is gone")

        // The album becomes two rows, whichever of them reports first.
        for order in [[1, 2], [2, 1]] {
            let pin = OlderPagePin()
            pin.measure(1, at: row(2, top: 300), layout: 0)
            for message in order { pin.measure(message, at: row(message, top: message == 1 ? 260 : 400), layout: 0) }
            #expect(pin.row(1)?.top == 260)
            #expect(pin.row(2)?.top == 400)
            pin.measure(2, at: nil, layout: 0)
            #expect(pin.row(2) == nil)
            #expect(pin.row(1)?.top == 260)
        }

        // Two rows become one. The second goes after the first has its new last message, and can report once more before.
        for reportsOnceMore in [false, true] {
            let pin = OlderPagePin()
            pin.measure(1, at: row(1), layout: 0)
            pin.measure(2, at: row(2, top: 180), layout: 0)
            pin.measure(1, at: row(2, height: 200), layout: 0)
            #expect(pin.row(2)?.height == 200, "the latest report counts")
            if reportsOnceMore { pin.measure(2, at: row(2, top: 190), layout: 0) }
            pin.measure(2, at: nil, layout: 0)
            #expect(pin.row(1) == nil)
            #expect(pin.row(2)?.height == 200, "the row that went took the other one's place with it")
        }
    }

    @Test("At its end a thread takes no row further up, and at its top none further down")
    func limit() {
        let pin = OlderPagePin()
        pin.look = .init(isAtTop: true, isAtEnd: true)
        #expect(pin.limit(for: 1, at: 0.5) == nil, "a row that is not drawn")
        // Its middle is at 130, 350 and 570 of 700. In the second case it is in its place already.
        for (top, atTop, atEnd) in [(CGFloat(80), UnitPoint?.some(.top), UnitPoint?.none), (300, nil, nil), (520, nil, .bottom)] {
            pin.measure(1, at: row(1, top: top), layout: 0)
            pin.look = .init()
            #expect(pin.limit(for: 1, at: 0.5) == nil, "between its top and its end, with the row at \(top)")
            pin.look = .init(isAtTop: true)
            #expect(pin.limit(for: 1, at: 0.5) == atTop, "at its top, with the row at \(top)")
            pin.look = .init(isAtEnd: true)
            #expect(pin.limit(for: 1, at: 0.5) == atEnd, "at its end, with the row at \(top)")
        }
        // A part of an album can be anywhere in the row, so all of the row has to be past the place.
        pin.measure(1, at: row(1, top: 320), layout: 0)
        #expect(pin.limit(for: 1, at: 0.5) == .bottom)
        #expect(pin.limit(for: 1, at: 0.5, anyPart: true) == nil)
        pin.measure(1, at: row(1, top: 360), layout: 0)
        #expect(pin.limit(for: 1, at: 0.5, anyPart: true) == .bottom)
    }

    @Test("A row is on screen while some of it is in view")
    func isOnScreen() {
        let pin = OlderPagePin()
        #expect(!pin.isOnScreen(1))
        for (top, isSeen) in [(-100.0, false), (-99, true), (699, true), (700, false)] {
            pin.measure(1, at: row(1, top: top), layout: 0)
            #expect(pin.isOnScreen(1) == isSeen, "at \(top)")
        }
    }

    @Test("A new scroll view starts with no row, and the old one is not heard")
    func layouts() {
        let pin = OlderPagePin()
        pin.measure(1, at: row(1), layout: 0)
        pin.measure(2, at: row(2), layout: 1)
        pin.measure(1, at: row(1), layout: 0)
        pin.measure(2, at: nil, layout: 0)
        pin.hold([1, 2])
        #expect(pin.held?.message == 2)
    }

    @Test("A thread that moves without a scroll phase, as after a tap on the status bar, is not at rest")
    func motionWithoutAPhase() async throws {
        let pin = OlderPagePin()
        #expect(pin.isResting)
        pin.moved()
        #expect(!pin.isStill)
        try await Task.sleep(for: .milliseconds(150))
        #expect(pin.isStill)
        pin.isResting = false
        #expect(!pin.isStill)
    }

    @Test("The anchor puts the row's bottom back, whatever its new height")
    func anchor() {
        let row = row(1, top: 80, height: 100)
        for height in [60.0, 100, 900] {
            let top = row.anchor(height: height).y * (700 - height)
            #expect(abs(top + height - 180) < 0.001)
        }
    }
}
