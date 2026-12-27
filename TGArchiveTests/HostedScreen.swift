import SwiftUI
import Testing
import UIKit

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
        let end = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < end {
            if isReady(self) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return isReady(self)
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
