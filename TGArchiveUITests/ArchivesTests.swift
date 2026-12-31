import XCTest

/// Several archives in one app, on two demo servers. The owner's login on the first one reads every chat; `family` on the
/// second one reads three, so a chat list also shows whose it is.
final class ArchivesTests: DemoTestCase {
    private var otherURL = ""
    private var rows: XCUIElementQuery { app.descendants(matching: .any).matching(identifier: "archive.row") }

    private func row(_ text: String) -> XCUIElement {
        rows.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private var firstHost: String { host(of: demoURL) }
    private var otherHost: String { host(of: otherURL) }
    private func host(of url: String) -> String { url.replacing("http://", with: "") }

    /// The owner on the first server.
    private func signInToTheFirst() throws {
        guard let url = Demo.otherURL else {
            throw XCTSkip("TGARCHIVE_DEMO_URL_2 is not set; start a second demo with scripts/demo-server.sh")
        }
        otherURL = url
        try launchSignedOut()
        signIn(username: Demo.masterUsername, password: Demo.masterPassword)
    }

    private func openSettings() {
        tap(tab(2), until: rows.firstMatch, "Settings shows no saved archive")
    }

    private func addTheOther() {
        openSettings()
        tapAdd()
        signIn(username: Demo.viewerUsername, password: Demo.viewerPassword, on: otherURL)
    }

    private func tapAdd() {
        let add = element("archives.add")
        for _ in 0..<4 where !(add.exists && add.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        tap(add, until: element("connect.address"), "Add Archive shows no connect screen")
    }

    /// The chat list of the owner has a folder and many chats, the one of `family` three.
    private func expectChats(ofTheOther isOther: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        // While iOS asks to save the password, the list under the question cannot be read.
        let notNow = app.buttons["Not Now"].firstMatch
        let deadline = Date().addingTimeInterval(serverAnswer)
        var count = 0
        repeat {
            if notNow.exists { notNow.tap() }
            count = try identifiers(prefixed: "chat.row.").count
            if isOther ? count == 3 : count > 3 { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < deadline
        XCTFail("\(count) chats", file: file, line: line)
    }

    private func pick(_ host: String) {
        let row = row(host)
        tap(element("archives.switch"), until: row, "the switcher does not list \(host)")
        row.tap()
        XCTAssertTrue(element("archives.switch.cancel").waitForNonExistence(timeout: 10))
    }

    func testAddCancelAndSwitch() throws {
        try signInToTheFirst()
        try expectChats(ofTheOther: false)
        XCTAssertFalse(element("archives.switch").exists, "with one archive there is nothing to switch")

        // A cancel on either screen of the flow leaves the open archive as it was.
        openSettings()
        XCTAssertEqual(rows.count, 1)
        tapAdd()
        XCTAssertEqual(app.textFields["connect.address"].value as? String, app.textFields["connect.address"].placeholderValue,
                       "the address does not start empty")
        XCTAssertFalse(element("connect.demo").exists, "the demo is offered over an open archive")
        element("connect.cancel").tap()
        XCTAssertTrue(element("connect.address").waitForNonExistence(timeout: 10))
        tapAdd()
        openSignIn(on: otherURL)
        app.segmentedControls.buttons["Account"].tap()
        XCTAssertNotEqual(app.textFields["signin.username"].value as? String, Demo.masterUsername,
                          "the name of one server is offered to another")
        element("signin.cancel").tap()
        XCTAssertTrue(element("signin.submit").waitForNonExistence(timeout: 10))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(row(firstHost).isSelected)

        tapAdd()
        signIn(username: Demo.viewerUsername, password: Demo.viewerPassword, on: otherURL)
        try expectChats(ofTheOther: true)

        // Two taps on the Chats screen, there and back, without a password.
        let switcher = element("archives.switch")
        XCTAssertTrue(switcher.waitForExistence(timeout: 10), "no switcher with two archives")
        XCTAssertTrue(switcher.label.contains(Demo.viewerUsername), switcher.label)
        tap(switcher, until: row(otherHost), "the switcher does not open")
        element("archives.switch.cancel").tap()
        XCTAssertTrue(element("archives.switch.cancel").waitForNonExistence(timeout: 10))
        // Its frame has the 36 points of every button in the bar. A finger gets 44: three points above it count too.
        switcher.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: -3)).tap()
        XCTAssertTrue(row(otherHost).waitForExistence(timeout: 10), "a tap just above the switcher does not open it")
        XCTAssertTrue(row(otherHost).isSelected && !row(firstHost).isSelected)
        element("archives.switch.cancel").tap()
        XCTAssertTrue(element("archives.switch.cancel").waitForNonExistence(timeout: 10))
        pick(firstHost)
        try expectChats(ofTheOther: false)
        XCTAssertTrue(switcher.label.contains(Demo.masterUsername), switcher.label)
        pick(otherHost)
        try expectChats(ofTheOther: true)

        // The one that was open opens again.
        app.launch()
        try expectChats(ofTheOther: true)
    }

    func testSignOutOfARowAndOfTheOpenOne() throws {
        try signInToTheFirst()
        addTheOther()
        try expectChats(ofTheOther: true)
        openSettings()
        app.signOut(row: row(firstHost), expecting: firstHost)
        XCTAssertTrue(row(otherHost).isSelected, "the open archive closed with another one's sign-out")
        tab(0).tap()
        XCTAssertFalse(element("archives.switch").exists, "nothing is left to switch to")
        try expectChats(ofTheOther: true)

        // The last one leads to today's sign-in screen.
        app.launch()
        XCTAssertTrue(app.signOutIfSignedIn())
        XCTAssertFalse(rows.firstMatch.exists)
    }

    func testSignOutShowsTheOthersAndSignOutOfAllEndsThem() throws {
        try signInToTheFirst()
        addTheOther()
        openSettings()
        let signOut = element("settings.signOut")
        for _ in 0..<8 where !(signOut.exists && signOut.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        signOut.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.4)).tap()
        XCTAssertTrue(app.buttons["settings.signOut.confirm"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(elements(containing: "Your other archives stay").firstMatch.exists)
        XCTAssertFalse(elements(containing: "next time").firstMatch.exists, "Add Archive opens empty while others are left")
        app.buttons["settings.signOut.confirm"].firstMatch.tap()

        // The list, and no archive by itself, also after a relaunch.
        for _ in 0..<2 {
            XCTAssertTrue(row(firstHost).waitForExistence(timeout: 20), "the archives that are left do not show")
            XCTAssertEqual(rows.count, 1)
            XCTAssertFalse(tab(2).exists, "an archive opened by itself")
            XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'Your archives'")).count, 1,
                           "the page names itself more than once")
            app.launch()
        }
        XCTAssertTrue(row(firstHost).waitForExistence(timeout: 20))
        tapAdd()
        signIn(token: Demo.shareToken, on: otherURL)
        XCTAssertTrue(element("archives.switch").waitForExistence(timeout: 20))
        openSettings()
        app.signOutOfAll()
        XCTAssertFalse(rows.firstMatch.exists)
        XCTAssertEqual(app.textFields["connect.address"].value as? String, app.textFields["connect.address"].placeholderValue,
                       "the last address stays after Sign Out of All")
        app.launch()
        XCTAssertTrue(element("connect.address").waitForExistence(timeout: 20))
        XCTAssertFalse(rows.firstMatch.exists)
    }

    /// The owner of the second server makes a share link and then deletes it while it is open here.
    func testAnArchiveThatEndedAsksForANewSignIn() async throws {
        try signInToTheFirst()
        let admin = try await Admin(url: otherURL)
        let link = try await admin.makeLink(named: "Trip")
        openSettings()
        tapAdd()
        signIn(token: link.token, on: otherURL)
        XCTAssertTrue(elements(prefixed: "chat.row.").firstMatch.waitForExistence(timeout: serverAnswer))
        try await admin.delete(link)
        await admin.signOut()

        // Its own sign-in, on the side of the share links, with the way to the others.
        app.launch()
        XCTAssertTrue(element("signin.token").waitForExistence(timeout: serverAnswer), "the sign-in is not about the share link")
        XCTAssertTrue(element("signin.notice").exists)
        let others = row(firstHost)
        for _ in 0..<4 where !(others.exists && others.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertEqual(rows.count, 1)
        for _ in 0..<4 where !element("signin.token").isHittable { app.collectionViews.firstMatch.swipeDown() }
        replaceText(in: element("signin.token"), with: "synthetic-token")
        for _ in 0..<4 where !(others.exists && others.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        others.tap()
        try expectChats(ofTheOther: false)

        // Its row stays, says so, and leads to the sign-in over the open archive, which offers to remove it.
        openSettings()
        XCTAssertEqual(row("Trip").value as? String, "Sign in again")
        row("Trip").tap()
        XCTAssertTrue(element("signin.token").waitForExistence(timeout: 10))
        XCTAssertFalse((element("signin.token").value as? String ?? "").contains("synthetic"), "what was typed before is still there")
        let remove = element("archives.remove")
        for _ in 0..<4 where !(remove.exists && remove.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        remove.tap()
        XCTAssertTrue(element("signin.submit").waitForNonExistence(timeout: 10))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(row(firstHost).isSelected)
    }

    /// The only archive ends, and its reader looks at another server, goes back, and at last removes it.
    func testNothingTypedStaysOnTheSignInScreens() async throws {
        guard let url = Demo.otherURL else { throw XCTSkip("TGARCHIVE_DEMO_URL_2 is not set") }
        otherURL = url
        let admin = try await Admin(url: otherURL)
        let link = try await admin.makeLink(named: "Trip")
        try launchSignedOut()
        signIn(token: link.token, on: otherURL)
        try await admin.delete(link)
        await admin.signOut()
        app.launch()
        XCTAssertTrue(element("signin.token").waitForExistence(timeout: serverAnswer))
        replaceText(in: element("signin.token"), with: "synthetic-token")

        let address = app.textFields["connect.address"]
        for _ in 0..<2 {
            element("signin.changeServer").tap()
            XCTAssertTrue(address.waitForExistence(timeout: 10))
            XCTAssertEqual(address.value as? String, otherURL, "what was typed before is still there")
            replaceText(in: address, with: "https://archive.example/#token=synthetic")
            element("connect.cancel").tap()
            XCTAssertTrue(address.waitForNonExistence(timeout: 10))
        }
        XCTAssertFalse((element("signin.token").value as? String ?? "").contains("synthetic"))
        replaceText(in: element("signin.token"), with: "synthetic-token")
        let remove = element("archives.remove")
        for _ in 0..<4 where !(remove.exists && remove.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        remove.tap()
        openSignIn(on: otherURL)
        app.segmentedControls.buttons["Share link"].tap()
        XCTAssertTrue(element("signin.token").waitForExistence(timeout: 10))
        XCTAssertFalse((element("signin.token").value as? String ?? "").contains("synthetic"), "the token is still there")
    }
}

/// The owner of a demo server, over its API.
private struct Admin {
    struct Link { let id: Int, token: String }

    private let url: URL
    private let session = URLSession(configuration: .ephemeral)

    init(url: String) async throws {
        self.url = URL(string: url)!
        _ = try await send("POST", "api/login", ["username": Demo.masterUsername, "password": Demo.masterPassword])
    }

    /// A link to the demo's Weekend Hikers. Every demo server gives its chats ids of its own.
    func makeLink(named label: String) async throws -> Link {
        let chats = try await send("GET", "api/chats")["chats"] as? [[String: Any]]
        let ref = try XCTUnwrap(chats?.first { $0["title"] as? String == "Weekend Hikers" }?["ref"] as? String,
                                "the demo server has no chat Weekend Hikers")
        let answer = try await send("POST", "api/admin/tokens", ["label": label, "allowed_chat_refs": [ref]])
        return Link(id: try XCTUnwrap(answer["id"] as? Int), token: try XCTUnwrap(answer["token"] as? String))
    }

    func delete(_ link: Link) async throws { _ = try await send("DELETE", "api/admin/tokens/\(link.id)") }
    func signOut() async { _ = try? await send("POST", "api/logout") }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: url.appending(path: path))
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, "\(method) \(path)")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
