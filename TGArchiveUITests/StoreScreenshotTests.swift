import XCTest

/// The App Store screenshots, from the demo's invented archive only, in portrait. They need a 6.9-inch iPhone
/// (1320 x 2868 pixels) or a 13-inch iPad (2064 x 2752 pixels). With `TGARCHIVE_SCREENSHOT_DIR` set the PNGs are
/// written there and another screen size fails; without it the test skips on other screens and keeps the shots
/// as attachments in the result bundle.
final class StoreScreenshotTests: DemoTestCase {
    static let phoneSize = CGSize(width: 1320, height: 2868)
    static let padSize = CGSize(width: 2064, height: 2752)

    private var directory: URL?
    private var index = 0

    func testStoreScreenshots() throws {
        XCUIDevice.shared.orientation = .portrait
        try launchSignedOut()
        let size = Self.pixelSize(XCUIScreen.main.screenshot())
        let (storeSize, device) = isPad ? (Self.padSize, "a 13-inch iPad (2064 x 2752 px)")
            : (Self.phoneSize, "a 6.9-inch iPhone (1320 x 2868 px)")
        directory = Demo.env("TGARCHIVE_SCREENSHOT_DIR").map { URL(fileURLWithPath: $0, isDirectory: true) }
        if size != storeSize {
            if directory != nil {
                XCTFail("store screenshots need \(device), this one is \(size)")
            }
            throw XCTSkip("store screenshots need \(device), this one is \(size)")
        }
        if let directory {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        signIn(username: Demo.masterUsername, password: Demo.masterPassword)
        if isPad {
            try padScreenshots()
        } else {
            try phoneScreenshots()
        }
    }

    /// The iPhone set: the chat list, a thread, a photo, a location card, search results.
    private func phoneScreenshots() throws {
        // The chat list, with its avatars loaded.
        XCTAssertTrue(elements(prefixed: "chat.row.").firstMatch.waitForExistence(timeout: serverAnswer))
        settle()
        shoot("chats")

        // A thread with a poll, a voice note and its transcript. The nearest photo is two stickers further on,
        // below the screen, so it gets its own shot in the viewer.
        openChat(titled: "Weekend Hikers")
        let poll = elements(containing: "Where should we go next Sunday?").firstMatch
        XCTAssertTrue(scrollThread(downUntil: poll), "no poll in Weekend Hikers")
        settle()
        shoot("thread")
        let photos = app.buttons.matching(NSPredicate(format: "label == 'Photo'"))
        func clearPhoto() -> XCUIElement? { photos.allElementsBoundByIndex.first { isClearOfTheBars($0) } }
        for _ in 0..<8 where clearPhoto() == nil { dragThread(down: -0.3) }
        let photo = try XCTUnwrap(clearPhoto(), "no photo clear of the bars after the poll")

        // The photo, full screen.
        photo.tap()
        XCTAssertTrue(element("media.viewer.photo").waitForExistence(timeout: serverAnswer))
        settle()
        shoot("photo")
        element("media.viewer.done").tap()
        goBack()

        // A venue card in a private chat, with the location and live location under it.
        settleLocations()
        shoot("location")
        goBack()

        // Search results across every chat.
        tab(1).tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("trail\n")
        XCTAssertTrue(elements(prefixed: "search.row.").firstMatch.waitForExistence(timeout: serverAnswer))
        settle()
        shoot("search")
    }

    /// The iPad set, each with the list beside what it opened: a thread with photos, a photo, a chat with
    /// location cards, search results with a hit open, a forum's topics with a topic open.
    private func padScreenshots() throws {
        XCTAssertTrue(elements(prefixed: "chat.row.").firstMatch.waitForExistence(timeout: serverAnswer))
        openChat(titled: "Weekend Hikers")
        settle()
        shoot("chats")

        // The newest photo in the thread, full screen.
        try photoClearOfTheTabs().tap()
        XCTAssertTrue(element("media.viewer.photo").waitForExistence(timeout: serverAnswer))
        settle()
        shoot("photo")
        element("media.viewer.done").tap()

        // A private chat with a venue, a location and a live location.
        settleLocations()
        shoot("location")

        // Search results, with a hit open at its message.
        tab(1).tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("trail\n")
        let hit = elements(prefixed: "search.row.").firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: serverAnswer))
        hit.tap()
        XCTAssertTrue(elements(prefixed: "message.").firstMatch.waitForExistence(timeout: serverAnswer))
        settle()
        shoot("search")

        // A forum's topics, with one topic open.
        tab(0).tap()
        let forum = elements(prefixed: "chat.row.").matching(NSPredicate(format: "label CONTAINS 'Maker Space'"))
            .firstMatch
        XCTAssertTrue(forum.waitForExistence(timeout: 10), "no Maker Space forum")
        // A tap while the tab still comes in can be lost, and a slow machine can need long for the topics.
        settle()
        forum.tap()
        settle()
        let topic = elements(prefixed: "topic.row.").firstMatch
        XCTAssertTrue(topic.waitForExistence(timeout: serverAnswer), "Maker Space shows no topic")
        topic.tap()
        XCTAssertTrue(elements(prefixed: "message.").firstMatch.waitForExistence(timeout: serverAnswer))
        settle()
        shoot("topics")
    }

    /// Opens the chat with the location cards and settles. The app asks for a picture once per opening: one that a slow
    /// machine did not get in time comes only when the chat is opened again: up to three times in all.
    private func settleLocations(file: StaticString = #filePath, line: UInt = #line) {
        showLocations(file: file, line: line)
        for _ in 0..<2 {
            guard gap(after: 45) != nil else { return }
            if isPad {
                // The chat sits beside the list, and only another one takes its place.
                openChat(titled: "Weekend Hikers", file: file, line: line)
                XCTAssertTrue(elements(containing: "Elm Street Bakery").firstMatch.waitForNonExistence(timeout: serverAnswer),
                              "Juniper stays open", file: file, line: line)
            } else {
                goBack(file: file, line: line)
            }
            showLocations(file: file, line: line)
        }
        settle(file: file, line: line)
    }

    /// Opens the chat with the location cards at the venue.
    private func showLocations(file: StaticString, line: UInt) {
        openChat(titled: "Juniper", file: file, line: line)
        // On an iPad the messages of the chat before are still there for a moment.
        XCTAssertTrue(app.navigationBars["Juniper Vale"].waitForExistence(timeout: serverAnswer), "Juniper did not open",
                      file: file, line: line)
        XCTAssertTrue(elements(prefixed: "message.").firstMatch.waitForExistence(timeout: serverAnswer),
                      "Juniper shows no message", file: file, line: line)
        let venue = elements(containing: "Elm Street Bakery").firstMatch
        XCTAssertTrue(scrollThread(downUntil: venue), "no venue in Juniper", file: file, line: line)
        guard !isPad else { return }
        // Bring the card to the upper third, so the location and live location under it show too. Hold at the end
        // of the drag so the thread does not fling on.
        let screen = app.frame
        let shift = min(max((venue.frame.minY - screen.minY) / screen.height - 0.22, -0.4), 0.4)
        if abs(shift) > 0.05 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + shift / 2))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 - shift / 2))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
        }
        XCTAssertTrue(venue.isHittable, "the venue card left the screen", file: file, line: line)
    }

    /// Waits until every photo, avatar and map on the screen is drawn and nothing moves, and fails when one does not come,
    /// so that no picture with a gap reaches the store.
    private func settle(file: StaticString = #filePath, line: UInt = #line) {
        if let gap = gap(after: 90) {
            XCTFail("the screen is not complete after 90 s: \(gap)", file: file, line: line)
        }
    }

    /// Nil as soon as the screen is complete and still, otherwise what is wrong with it after `limit`.
    private func gap(after limit: TimeInterval) -> String? {
        let deadline = Date().addingTimeInterval(limit)
        var calmSince: Date?
        var last: Data?
        var missing = ""
        repeat {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            missing = whatIsMissing()
            let shot = XCUIScreen.main.screenshot().pngRepresentation
            if !missing.isEmpty || shot != last { calmSince = nil } else if calmSince == nil { calmSince = Date() }
            last = shot
            if let calmSince, Date().timeIntervalSince(calmSince) >= 1 { return nil }
        } while Date() < deadline
        return missing.isEmpty ? "it still changes" : missing
    }

    /// Empty when the screen is complete.
    private func whatIsMissing() -> String {
        // The app counts its pictures in the identifier of its window (`reportsPicture`).
        let prefix = "pictures.pending."
        let window = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
        guard window.exists else { return "the app does not count its pictures" }
        let pending = window.identifier.dropFirst(prefix.count)
        if pending != "0" { return "\(pending) pictures" }
        let screen = window.frame
        // In one step: what goes away between a look for it and a question about it fails the test.
        func frames(_ query: XCUIElementQuery) -> [CGRect] {
            query.allElementsBoundByIndex.compactMap { try? $0.snapshot().frame }
        }
        if frames(app.activityIndicators).contains(where: { $0.intersects(screen) }) {
            return "a page"
        }
        // Only the live location has a map from Apple in the demo, and SwiftUI does not say when it is drawn. One colour
        // covers 82 % or more of its empty grid and 47 % at most of a drawn map, with or without street names.
        for card in frames(elements(containing: "Last position")) where card.height > 100 {
            var map = card
            map.size.height = 140
            if map.intersects(screen), plainShare(of: map) > 0.65 { return "a map" }
        }
        return ""
    }

    /// How much of an area of the screen has its most common colour, give or take 12 of the 255 steps of each channel.
    /// 1 when there is no picture of it.
    private func plainShare(of area: CGRect) -> Double {
        guard let screen = XCUIScreen.main.screenshot().image.cgImage else { return 1 }
        let scale = CGFloat(screen.width) / app.frame.width
        let pixels = area.intersection(app.frame).applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        guard let image = screen.cropping(to: pixels) else { return 1 }
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
            .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var counts: [Int: Int] = [:]
        for index in stride(from: 0, to: bytes.count, by: 4) {
            counts[Int(bytes[index]) << 16 | Int(bytes[index + 1]) << 8 | Int(bytes[index + 2]), default: 0] += 1
        }
        guard let common = counts.max(by: { $0.value < $1.value })?.key else { return 1 }
        let near = counts.filter { colour, _ in
            [16, 8, 0].allSatisfy { abs((colour >> $0 & 255) - (common >> $0 & 255)) <= 12 }
        }
        return Double(near.values.reduce(0, +)) / Double(image.width * image.height)
    }

    private func shoot(_ name: String) {
        index += 1
        let fileName = String(format: "%02d-%@", index, name)
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = fileName
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let directory else { return }
        let url = directory.appendingPathComponent("\(fileName).png")
        XCTAssertNoThrow(try screenshot.pngRepresentation.write(to: url), "could not write \(url.path)")
    }

    static func pixelSize(_ screenshot: XCUIScreenshot) -> CGSize {
        let image = screenshot.image
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }
}
