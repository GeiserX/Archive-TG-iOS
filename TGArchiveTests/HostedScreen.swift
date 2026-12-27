import SwiftUI
import Testing
import UIKit

/// Looks until `isReady` holds, for up to `limit`. The time from one look to the next counts for a quarter of a second at
/// most: while a stalled machine gives the main thread no time, the app cannot get ready either. A cancelled wait ends at once.
@MainActor
func poll(for limit: Duration, every pause: Duration = .milliseconds(10), until isReady: () -> Bool) async -> Bool {
    var spent = Duration.zero
    var last = ContinuousClock.now
    while spent < limit, !Task.isCancelled {
        if isReady() { return true }
        try? await Task.sleep(for: pause)
        let now = ContinuousClock.now
        spent += min(now - last, .milliseconds(250))
        last = now
    }
    return isReady()
}

@Suite("Waiting in tests")
@MainActor
struct PollTests {
    @Test("A main thread that stands still for longer than the limit does not end the wait")
    func stall() async {
        var looks = 0
        #expect(await poll(for: .seconds(1)) {
            looks += 1
            if looks == 2 { Thread.sleep(forTimeInterval: 1.5) }
            return looks == 5
        })
    }

    @Test("A wait for what never comes ends")
    func never() async {
        let start = ContinuousClock.now
        #expect(await !poll(for: .milliseconds(300)) { false })
        #expect(ContinuousClock.now - start >= .milliseconds(300))
    }
}

/// A view in a window of its own, with its elements as VoiceOver finds them.
@MainActor
final class HostedScreen {
    let window: UIWindow

    init(_ view: some View) throws {
        // SwiftUI makes the elements only while an assistive app or a UI test asks.
        if let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
           let enable = dlsym(library, "_AXSSetAutomationEnabled") {
            unsafeBitCast(enable, to: (@convention(c) (Int32) -> Void).self)(1)
        }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
    }

    isolated deinit { window.isHidden = true }

    /// Up to 20 seconds, for a slow machine.
    @discardableResult
    func wait(until isReady: (HostedScreen) -> Bool) async -> Bool {
        await poll(for: .seconds(20)) { isReady(self) }
    }

    /// Until `isReady` has held at every look for `time`: something that still moves does not count.
    func waitUntilItStays(for time: Duration = .seconds(1), _ isReady: (HostedScreen) -> Bool) async -> Bool {
        var since: ContinuousClock.Instant?
        return await wait {
            guard isReady($0) else { since = nil; return false }
            if since == nil { since = .now }
            return since.map { ContinuousClock.now - $0 >= time } ?? false
        }
    }

    /// Scrolls to an offset in several moves, as a finger does, until the app shows that it heard of them. SwiftUI can answer
    /// a single jump with a report of the place before it, or take the thread back to its end.
    func scroll(_ view: UIScrollView, until isHeard: (HostedScreen) -> Bool, to offset: () -> CGFloat?) async -> Bool {
        var moves = 0
        return await wait {
            guard let offset = offset() else { return false }
            if moves > 2, abs(view.contentOffset.y - offset) < 2, isHeard($0) { return true }
            moves += 1
            view.setContentOffset(CGPoint(x: 0, y: offset + (moves.isMultiple(of: 2) ? 0 : 1)), animated: false)
            return false
        }
    }

    /// The views of one kind, from back to front.
    func views<View: UIView>(_ kind: View.Type) -> [View] {
        func all(in view: UIView) -> [View] { (view as? View).map { [$0] } ?? view.subviews.flatMap(all) }
        return all(in: window)
    }

    /// Whether a tap in the middle of this view reaches it.
    func takesTaps(_ view: UIView) -> Bool {
        let middle = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        return window.hitTest(middle, with: nil)?.isDescendant(of: view) == true
    }

    func element(_ label: String) -> NSObject? { element { $0 == label } }
    func element(_ matches: (String) -> Bool) -> NSObject? { elements.first { $0.accessibilityLabel.map(matches) ?? false } }

    /// Nothing inside a hidden view: a list keeps the cell of a row that left, hidden and with its old words.
    var elements: [NSObject] {
        func all(in object: NSObject, depth: Int) -> [NSObject] {
            guard depth < 60, (object as? UIView)?.isHidden != true else { return [] }
            var children = (object.accessibilityElements ?? []).compactMap { $0 as? NSObject }
            if let view = object as? UIView { children += view.subviews }
            return [object] + children.flatMap { all(in: $0, depth: depth + 1) }
        }
        // A view can list an element that is also reached through its subviews.
        var seen: Set<ObjectIdentifier> = []
        return all(in: window, depth: 0).filter { seen.insert(ObjectIdentifier($0)).inserted }
    }
}
