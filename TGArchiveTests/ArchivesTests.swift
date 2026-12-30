import AVFoundation
import Foundation
import SwiftUI
import Synchronization
import Testing
@testable import TGArchive

/// Several archives in one app: one test or more for each rule of the design, with its number in the name.
@MainActor
@Suite("Several archives")
struct ArchivesTests {
    private let home = ArchiveServer(), work = ArchiveServer()

    /// Two saved archives, the first one open.
    private func two() -> Phone { Phone([home.saved("ana"), work.saved("ben")]) }

    // MARK: - R1, what is kept where

    @Test("R1: one login that cannot be read takes no other with it, and its row stays")
    func oneBroken() async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben"), home.saved("cleo")])
        phone.vault.refuse([.load], for: "id-1")
        let store = await phone.launch()
        #expect(store.openName == "ana")
        #expect(store.names == ["ana", nil, "cleo"])
        await store.open("id-1")
        #expect(store.problem == .unreadable && store.openName == "ana", "it closed an archive for one that it cannot open")
        await store.open("id-2")
        #expect(store.openName == "cleo")

        phone.vault.refuse([], for: "id-1")
        #expect(await phone.launch().names == ["ana", "ben", "cleo"])
    }

    @Test("R1: an open archive that cannot be read now keeps its place, and nothing opens in its stead")
    func openOneBroken() async {
        let phone = two()
        phone.vault.refuse([.load], for: "id-0")
        #expect(await phone.launch().phase == .archives)
        phone.vault.refuse([], for: "id-0")
        #expect(await phone.launch().openName == "ana")
    }

    @Test("R1: outside the Keychain are only made-up ids, their order and the open one")
    func onlyIds() async throws {
        let phone = Phone()
        let store = await phone.launch()
        try await store.connect(home.url)
        try await store.signIn(username: "ana", password: "right")
        try await store.add(work, token: "Hike-1")
        let text = String(decoding: try #require(phone.defaults.data(forKey: ArchiveList.key)), as: UTF8.self)
        for secret in ["ana", "Hike", home.mock.host, work.mock.host, "viewer", StoredSession.fingerprint(ofToken: "Hike-1")] {
            #expect(!text.contains(secret), "\(secret) is in \(text)")
        }
        #expect(Set(try #require(phone.list).ids) == Set(phone.vault.records.keys))
        #expect(!phone.vault.records.values.contains { "\($0)".contains("Hike-1") }, "the token was kept")
    }

    @Test("R1: a list that cannot be read any more loses no login")
    func unreadableList() async {
        let phone = two()
        phone.defaults.set(Data("nonsense".utf8), forKey: ArchiveList.key)
        let store = await phone.launch()
        #expect(store.phase == .archives && Set(store.names) == ["ana", "ben"])
        #expect(home.logouts.isEmpty && work.logouts.isEmpty)
    }

    // MARK: - R2, the update

    /// What the version with one login left on the phone.
    private func old(_ login: StoredSession, current: String?) -> Phone {
        let phone = Phone(MemoryVault(login))
        if let current { phone.defaults.set(current, forKey: "currentLogin") }
        return phone
    }

    @Test("R2: the old login is the first entry and stays open, with today's check and nothing else", arguments: ["one", nil] as [String?])
    func update(id: String?) async throws {
        let phone = old(home.saved("ana", id: id), current: id)
        let store = await phone.launch()
        #expect(store.openName == "ana" && store.archives.count == 1 && store.openArchive == store.archives[0].id)
        #expect(home.mock.requests.map(\.path) == ["/api/auth/check"])
        #expect(phone.defaults.string(forKey: "currentLogin") != id, "a launch without a list would take it over again")

        // It is a login like the others from now on.
        try await store.add(work, username: "ben")
        #expect(store.names == ["ana", "ben"])
        await store.open(try #require(store.id(of: "ana")))
        #expect(store.openName == "ana")
        await store.signOut()
        #expect(store.names == ["ben"] && home.logouts == ["viewer_auth=ana-saved"])
        #expect(await phone.launch().names == ["ben"], "the update brought it back")
    }

    @Test("R2: a login that was over for the old version stays over", arguments: [("one", ""), ("one", "other"), (nil, "other"), ("one", nil)] as [(String?, String?)])
    func updateOver(id: String?, current: String?) async {
        let phone = old(home.saved("ana", id: id), current: current)
        phone.vault.refuse([.delete])
        for _ in 0..<2 {
            let store = await phone.launch()
            #expect(store.phase == .connect && store.archives.isEmpty)
        }
        phone.vault.refuse([])
        #expect(await phone.launch().phase == .connect)
        #expect(phone.vault.records.isEmpty && home.mock.requests.isEmpty)
    }

    @Test("R2: while the old login cannot be read the update stays due, and one added meanwhile does not overwrite it")
    func updateLater() async throws {
        let phone = old(home.saved("ana", id: "one"), current: "one")
        phone.vault.refuse([.load], for: oldRecordName)
        let store = await phone.launch()
        #expect(store.phase == .connect && phone.vault.records.count == 1)
        try await store.connect(work.url)
        try await store.signIn(username: "ben", password: "right")
        #expect(await phone.launch().names == ["ben"])

        phone.vault.refuse([], for: oldRecordName)
        let next = await phone.launch()
        #expect(next.openName == "ben" && next.names == ["ana", "ben"])
        await next.open(oldRecordName)
        #expect(next.openName == "ana")
    }

    @Test("R2: an app closed at any moment of the update finds the login again")
    func updateClosed() async throws {
        let phone = old(home.saved("ana", id: "one"), current: "one")
        let closed = try await phone.closedAtEachWrite { _ = await phone.launch() }
        #expect(closed.count > 2)
        for phone in closed {
            for _ in 0..<2 {
                let store = await phone.launch()
                #expect(store.openName == "ana" && store.archives.count == 1)
            }
        }
        #expect(home.logouts.isEmpty)
    }

    // MARK: - R3, the switch

    @Test("R3: a switch signs nobody out, and clears everything of the first archive before the second one is asked")
    func change() async throws {
        let phone = two()
        let store = await phone.launch()
        let url = home.address.baseURL.appending(path: "media/r/1")
        let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        phone.cache.storeCachedResponse(CachedURLResponse(response: answer, data: Data([1])), for: URLRequest(url: url))
        try phone.leaveAFile()
        let wipes = Counter()
        store.addWipeStep { wipes.count += 1 }
        let root = phone.files.root.path(percentEncoded: false), cache = phone.cache
        let leftovers = Mutex<[String]>([])
        work.special { _ in
            if FileManager.default.fileExists(atPath: root) { leftovers.withLock { $0.append("files") } }
            if cache.cachedResponse(for: URLRequest(url: url)) != nil { leftovers.withLock { $0.append("cache") } }
            return nil
        }
        let first = try #require(store.open)

        await store.open("id-1")
        #expect(store.openName == "ben" && store.openArchive == "id-1")
        #expect(leftovers.withLock { $0 } == [])
        #expect(wipes.count == 1 && first.client.hasEnded)
        #expect(home.logouts.isEmpty && work.logouts.isEmpty && home.checks == 1)
        #expect(phone.list?.isCleanupDue == false)
        #expect(await phone.launch().openName == "ben")
    }

    /// No view goes away here.
    @Test("R3: the store itself stops the players", arguments: ["switch", "sign-out", "all", "end"])
    func playersStop(way: String) async throws {
        let store = await two().launch()
        let item = AVPlayerItem(url: try voiceNoteFixture())
        let player = PlayerFactory.player(for: item)
        // As the full-screen viewer plays a GIF, which starts again by itself.
        let queue = PlayerFactory.watched(AVQueuePlayer())
        let looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: try voiceNoteFixture()))
        try await waitFor { queue.currentItem != nil }
        player.play()
        queue.play()
        switch way {
        case "switch": await store.open("id-1")
        case "sign-out": await store.signOut()
        case "all": await store.signOutOfAll()
        default: await store.sessionEnded()
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(player.currentItem == nil && player.rate == 0)
        #expect(queue.currentItem == nil && queue.items().isEmpty, "the GIF goes on: \(looper.loopCount)")
    }

    @Test("R3: A, B and A again: each opening is a new one, and what comes late from an older one changes nothing")
    func lateAnswers() async throws {
        let phone = two()
        let gate = MockServer.Gate(), isFirst = Mutex(true)
        // The first check of A is still on its way while the user goes to B and back.
        home.special { request in
            guard request.path == "/api/auth/check", isFirst.withLock({ let was = $0; $0 = false; return was }) else { return nil }
            var answer = MockServer.Response.json(#"{"authenticated": false, "auth_required": true}"#)
            answer.gate = gate
            return answer
        }
        let store = phone.store()
        let launch = Task { await store.restore() }
        try await waitFor { home.checks == 1 }
        let first = try #require(store.open)
        await store.open("id-1")
        let second = try #require(store.open)
        await store.open("id-0")
        let third = try #require(store.open)
        #expect(Set([first.opening, second.opening, third.opening]).count == 3)

        gate.open()
        await launch.value
        await store.sessionEnded(first.client)
        await store.sessionEnded(second.client)
        #expect(store.open == third && store.connectionProblem == nil)
        #expect(phone.vault.records["id-0"]?.cookie == "ana-saved" && phone.vault.records["id-1"]?.cookie == "ben-saved")
        await #expect(throws: APIError.transport(.cancelled)) { try await first.client.data(for: .stats) }
    }

    @Test("R3: a late answer about downloads is not written to a login that was signed out meanwhile")
    func lateWrite() async throws {
        let phone = two()
        home.setNoDownload(["ana"])
        let gate = MockServer.Gate()
        home.special { request in
            guard request.path == "/api/auth/check" else { return nil }
            var answer = MockServer.Response.json(#"{"authenticated": true, "auth_required": true, "no_download": true}"#)
            answer.gate = gate
            return answer
        }
        let store = phone.store()
        let launch = Task { await store.restore() }
        try await waitFor { home.checks == 1 }
        await store.signOut("id-0")
        gate.open()
        await launch.value
        #expect(phone.vault.records.keys.sorted() == ["id-1"], "it made a record again")
        #expect(store.phase == .archives && store.names == ["ben"])
    }

    @Test("R3: an app closed at any moment of a switch opens one of the two, never with the files of the other")
    func changeClosed() async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        let closed = try await phone.closedAtEachWrite { await store.open("id-1") }
        #expect(closed.count > 2)
        var seen: Set<String?> = []
        for phone in closed {
            let hadFiles = phone.hasFiles
            let store = await phone.launch()
            seen.insert(store.openName)
            #expect(store.names == ["ana", "ben"])
            #expect(store.openName == "ana" || store.openName == "ben")
            #expect(store.openName == "ana" ? phone.hasFiles == hadFiles : !phone.hasFiles)
        }
        #expect(seen == ["ana", "ben"])
        #expect(home.logouts.isEmpty && work.logouts.isEmpty)
    }

    @Test("R3: files that cannot be deleted now stay due, and go before the next archive that opens")
    func cleanupLater() async throws {
        let phone = two()
        let store = await phone.launch()
        let file = try phone.leaveAFile()
        let folder = file.deletingLastPathComponent().path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        await store.open("id-1")
        #expect(phone.hasFiles && phone.list?.isCleanupDue == true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        #expect(await phone.launch().openName == "ben")
        #expect(!phone.hasFiles && phone.list?.isCleanupDue == false)
    }

    @Test("R3: a switch or an add that fails keeps the cleanup due that an earlier switch still owes", arguments: ["switch", "add"])
    func cleanupStaysDue(what: String) async throws {
        // Closed in the middle of a switch to an archive that this device cannot read now.
        let phone = Phone([home.saved("ana"), work.saved("ben"), work.saved("cleo")], open: 1)
        var list = try #require(phone.list)
        list.isCleanupDue = true
        list.write(to: phone.defaults)
        try phone.leaveAFile()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: phone.files.root.appending(path: "chat/1").path())
        phone.vault.refuse([.load])
        let store = await phone.launch()
        #expect(store.phase == .archives)
        if what == "switch" {
            await store.open("id-2")
            #expect(store.problem == .unreadable)
        } else {
            store.startAdding()
            try await store.connect(home.url)
            await #expect(throws: SessionError.notSaved) { try await store.signIn(username: "dora", password: "right") }
        }
        #expect(phone.hasFiles && phone.list?.isCleanupDue == true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: phone.files.root.appending(path: "chat/1").path())
        phone.vault.refuse([])
        #expect(await phone.launch().openName == "ben")
        #expect(!phone.hasFiles)
    }

    // MARK: - R4, the launch

    @Test("R4: a launch opens the one that was open and asks no other server")
    func launch() async {
        let phone = Phone([home.saved("ana"), work.saved("ben")], open: 1)
        let store = await phone.launch()
        #expect(store.openName == "ben" && work.checks == 1 && home.mock.requests.isEmpty)
    }

    @Test("R4: when none was open the list shows, and no server is asked")
    func launchList() async {
        let store = await Phone([home.saved("ana"), work.saved("ben")], open: nil).launch()
        #expect(store.phase == .archives && store.openArchive == nil)
        #expect(home.mock.requests.isEmpty && work.mock.requests.isEmpty)
    }

    // MARK: - R5, expired and ended

    @Test("R5: a session that ends on the server marks its own row only, and its cookie goes")
    func ended() async throws {
        let phone = two()
        let store = await phone.launch()
        let session = try #require(store.open)
        await store.sessionEnded(session.client)
        #expect(store.phase == .signIn(home.address, prefilledToken: nil, reason: .ended) && store.phaseArchive?.id == "id-0")
        #expect(store.archives.map { $0.needsSignIn(at: phone.now) } == [true, false])
        #expect(phone.vault.records["id-0"]?.cookie == nil && phone.vault.records["id-1"]?.cookie == "ben-saved")

        await store.open("id-1")
        #expect(store.openName == "ben")
        // Chosen again, it asks for the sign-in over the one that is open.
        await store.open("id-0")
        #expect(store.adding == .signIn(home.address, prefilledToken: nil, reason: .ended, row: "id-0") && store.openName == "ben")
        #expect(home.checks == 1, "a dead login was sent again")
    }

    @Test("R5: a saved login past its date asks for a sign-in without asking the server, and its cookie goes at the launch")
    func expired() async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben", expires: .distantPast)])
        let store = await phone.launch()
        #expect(phone.vault.records["id-1"]?.cookie == nil)
        #expect(store.archives.map { $0.needsSignIn(at: phone.now) } == [false, true])
        await store.open("id-1")
        #expect(store.adding == .signIn(work.address, prefilledToken: nil, reason: .expired, row: "id-1"))
        #expect(work.mock.requests.isEmpty && store.openName == "ana")
    }

    @Test("R5: a sign-in from a row takes its place, whatever name the server gives")
    func sameRow() async throws {
        let phone = Phone([home.saved("ana", expires: .distantPast), work.saved("ben")], open: 1)
        let store = await phone.launch()
        await store.open("id-0")
        try await store.signIn(username: "ana.maria", password: "right")
        #expect(store.names == ["ana.maria", "ben"] && store.openName == "ana.maria" && store.adding == nil)
        #expect(phone.vault.records.count == 2 && home.logouts.isEmpty)
        #expect(await phone.launch().names == ["ana.maria", "ben"])
    }

    @Test("R5: a sign-in to an expired row as someone who has a row already, open or not, leaves one row and one record",
          arguments: [true, false])
    func expiredRowAsAnother(isOpen: Bool) async throws {
        let phone = Phone([home.saved("ana", expires: .distantPast), home.saved("ben"), work.saved("cleo")], open: isOpen ? 1 : 2)
        let gate = MockServer.Gate()
        // The check of the open one is still on its way, and would write to its record.
        home.special { request in
            guard request.path == "/api/auth/check", request.cookie == "viewer_auth=ben-saved" else { return nil }
            var answer = MockServer.Response.json(#"{"authenticated": true, "auth_required": true, "no_download": true}"#)
            answer.gate = gate
            return answer
        }
        let store = phone.store()
        let launch = Task { await store.restore() }
        try await waitFor { store.open != nil }
        await store.open("id-0")
        try await store.signIn(username: "ben", password: "right")
        gate.open()
        await launch.value
        try await waitFor { home.logouts == ["viewer_auth=ben-saved"] }
        #expect(store.names == ["ben", "cleo"] && store.openName == "ben" && store.open?.noDownload == false)
        #expect(Set(phone.vault.records.keys) == Set(store.archives.map(\.id)))
        #expect(await phone.launch().names == ["ben", "cleo"])
    }

    @Test("R5: a server that lost its login setup says nothing about the login", arguments: ["setup_required", "proxy_auth"])
    func noVerdict(answer: String) async throws {
        let phone = two()
        home.special { _ in .json(#"{"authenticated": false, "auth_required": true, "\#(answer)": true}"#) }
        let store = await phone.launch()
        #expect(store.openName == "ana" && store.connectionProblem == (answer == "proxy_auth" ? .proxyAuthUnsupported : .setupRequired))
        #expect(phone.vault.records["id-0"]?.cookie == "ana-saved")
    }

    @Test("R5: a named login whose server is open to all by now keeps its name")
    func becameOpen() async throws {
        let phone = two()
        home.special { _ in .json(#"{"authenticated": true, "auth_required": false, "no_download": false}"#) }
        let store = await phone.launch()
        #expect(store.openName == "ana" && store.open?.noDownload == false)
        #expect(phone.vault.records["id-0"]?.username == "ana" && phone.vault.records["id-0"]?.role == .viewer)
    }

    // MARK: - R6, adding one

    /// The open archive goes on as if nothing had been.
    private func expectUntouched(_ store: SessionStore, _ phone: Phone, _ session: Session, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(store.open == session && !session.client.hasEnded, sourceLocation: sourceLocation)
        #expect(phone.hasFiles, sourceLocation: sourceLocation)
        #expect(phone.vault.records.count == 2 && phone.list?.open == "id-0" && phone.list?.ids.count == 2, sourceLocation: sourceLocation)
        #expect(home.logouts.isEmpty, sourceLocation: sourceLocation)
        #expect(phone.defaults.string(forKey: "lastServer") == home.url, sourceLocation: sourceLocation)
    }

    @Test("R6: a wrong address, a wrong password, a bad link, no network and a cancel leave the open archive as it was")
    func addFails() async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        let session = try #require(store.open), new = ArchiveServer()
        store.startAdding()
        #expect(store.adding == .connect)
        await #expect(throws: SessionError.invalidAddress) { try await store.connect("no address") }
        new.special { _ in .transportFailure(.notConnectedToInternet) }
        await #expect(throws: SessionError.self) { try await store.connect(new.url) }
        new.special(nil)
        try await store.connect(new.url)
        #expect(store.adding == .signIn(new.address, prefilledToken: nil, reason: nil, row: nil))
        await #expect(throws: SessionError.wrongCredentials) { try await store.signIn(username: "cleo", password: "wrong") }
        await #expect(throws: SessionError.invalidLink) { try await store.signIn(token: "bad") }
        expectUntouched(store, phone, session)
        #expect(store.adding != nil, "a failed try closed the flow")
        store.cancelAdding()
        #expect(store.adding == nil)
        expectUntouched(store, phone, session)
    }

    @Test("R6: the new login opens only once it is saved; before that nothing of the old one is closed")
    func add() async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        let session = try #require(store.open), new = ArchiveServer(), files = phone.files.root
        phone.vault.onSave { moment in
            MainActor.assumeIsolated {
                #expect(store.open == session && !session.client.hasEnded, "closed \(moment) the save")
                #expect(FileManager.default.fileExists(atPath: files.path(percentEncoded: false)))
            }
        }
        try await store.add(new, username: "cleo")
        phone.vault.onSave(nil)
        #expect(store.openName == "cleo" && store.names == ["ana", "ben", "cleo"] && store.adding == nil)
        #expect(!phone.hasFiles && session.client.hasEnded && home.logouts.isEmpty && home.sessions == ["ana-saved"])
    }

    @Test("R6: a login that this device does not save fails the add, and its server session ends",
          arguments: ["save", "load", "list"])
    func addNotSaved(what: String) async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        let session = try #require(store.open), new = ArchiveServer()
        store.startAdding()
        try await store.connect(new.url)
        if what == "list" { phone.defaults.refuses = [ArchiveList.key] } else { phone.vault.refuse([what == "save" ? .save : .load]) }
        await #expect(throws: SessionError.notSaved) { try await store.signIn(username: "cleo", password: "right") }
        phone.defaults.refuses = []
        phone.vault.refuse([])
        expectUntouched(store, phone, session)
        #expect(new.sessions.isEmpty && new.logouts == ["viewer_auth=cleo#1"])
        #expect(await phone.launch().names == ["ana", "ben"])
    }

    @Test("R6: a cancel makes a try harmless, however late its answer comes, and ends the session it made",
          arguments: ["/api/login", "/api/auth/check"])
    func addCancelled(at place: String) async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        let session = try #require(store.open), new = ArchiveServer()
        store.startAdding()
        try await store.connect(new.url)
        let gate = MockServer.Gate()
        new.special { request in
            guard request.path == place else { return nil }
            var answer = place == "/api/login"
                ? MockServer.Response.json(#"{"success": true}"#, headers: ["Set-Cookie": "viewer_auth=late; Path=/"])
                : .json(#"{"authenticated": true, "auth_required": true, "username": "cleo", "role": "viewer"}"#)
            answer.gate = gate
            return answer
        }
        let count = new.mock.requests(to: place).count
        let late = Task { try await store.signIn(username: "cleo", password: "right") }
        try await waitFor { new.mock.requests(to: place).count == count + 1 }
        store.cancelAdding()
        // A newer flow does not bring the older try back.
        store.startAdding()
        gate.open()
        await #expect(throws: SessionError.self) { try await late.value }
        expectUntouched(store, phone, session)
        #expect(store.adding == .connect && new.logouts.count == 1)
    }

    @Test("R6: a probe that was overtaken by a newer one moves nothing")
    func overtakenProbe() async throws {
        let store = await two().launch()
        let slow = ArchiveServer(), quick = ArchiveServer(), gate = MockServer.Gate()
        slow.special { _ in
            var answer = MockServer.Response.json(#"{"authenticated": false, "auth_required": true}"#)
            answer.gate = gate
            return answer
        }
        store.startAdding()
        let late = Task { try await store.connect(slow.url) }
        try await waitFor { slow.checks == 1 }
        try await store.connect(quick.url)
        gate.open()
        await #expect(throws: SessionError.self) { try await late.value }
        #expect(store.adding == .signIn(quick.address, prefilledToken: nil, reason: nil, row: nil))
    }

    @Test("R6: when the open archive ends during an add, that holds, and the add goes on", arguments: [true, false])
    func endsDuringAnAdd(signsOut: Bool) async throws {
        let phone = two()
        let store = await phone.launch()
        let new = ArchiveServer()
        store.startAdding()
        try await store.connect(new.url)
        if signsOut { await store.signOut("id-0") } else { await store.sessionEnded() }
        #expect(store.adding != nil && store.open == nil)
        try await store.signIn(username: "cleo", password: "right")
        #expect(store.openName == "cleo" && store.names == (signsOut ? ["ben", "cleo"] : ["ana", "ben", "cleo"]))
        #expect(store.adding == nil && phone.vault.records["id-0"]?.cookie == nil)
    }

    @Test("R6: an app closed at any moment of an add still has every archive that it had")
    func addClosed() async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        let new = ArchiveServer()
        let closed = try await phone.closedAtEachWrite { try await store.add(new, username: "cleo") }
        #expect(closed.count > 3)
        for phone in closed {
            let store = await phone.launch()
            #expect(store.names.prefix(2) == ["ana", "ben"] && (2...3).contains(store.archives.count))
            #expect(store.openName == "ana" || store.openName == "cleo" && !phone.hasFiles)
            #expect(phone.vault.records.values.allSatisfy { $0.cookie != nil })
        }
        #expect(home.logouts.isEmpty && work.logouts.isEmpty)
    }

    @Test("R6: a name used on one server is never offered to another")
    func noForeignName() async throws {
        let phone = Phone()
        let store = await phone.launch()
        try await store.connect(home.url)
        try await store.signIn(username: "ana", password: "right")
        #expect(store.lastUsername == "ana")
        await store.signOut()
        try await store.connect(work.url)
        #expect(store.lastUsername(on: work.address) == nil)
    }

    // MARK: - R7, the same login again

    @Test("R7: the same login again is replaced in place; the new one is saved first and only then the old session ends")
    func again() async throws {
        let phone = two()
        let store = await phone.launch()
        phone.vault.onSave { [home] moment in
            #expect(home.logouts.isEmpty, "\(moment) the save")
        }
        try await store.add(home, username: "ana")
        try await waitFor { home.logouts == ["viewer_auth=ana-saved"] }
        #expect(store.names == ["ana", "ben"] && store.openName == "ana" && home.sessions == ["ana#1"])
        #expect(phone.vault.records.count == 2 && phone.vault.records["id-0"] == nil)
        #expect(await phone.launch().names == ["ana", "ben"])
    }

    @Test("R7: when this device does not save the new one, the old one stays as it is, open or not",
          arguments: ["save", "load", "list"], [true, false])
    func againNotSaved(what: String, isOpen: Bool) async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben")], open: isOpen ? 0 : 1)
        let store = await phone.launch()
        store.startAdding()
        try await store.connect(home.url)
        if what == "list" { phone.defaults.refuses = [ArchiveList.key] } else { phone.vault.refuse([what == "save" ? .save : .load]) }
        await #expect(throws: SessionError.notSaved) { try await store.signIn(username: "ana", password: "right") }
        phone.defaults.refuses = []
        phone.vault.refuse([])
        #expect(home.logouts == ["viewer_auth=ana#1"] && home.sessions == ["ana-saved"])
        #expect(store.openName == (isOpen ? "ana" : "ben") && store.open?.client.hasEnded == false)
        #expect(phone.vault.records["id-0"]?.cookie == "ana-saved" && phone.vault.records.count == 2)
        await store.open("id-0")
        #expect(store.openName == "ana")
        #expect(await phone.launch().openName == "ana")
    }

    @Test("R7: an app closed at any moment of it has that login once")
    func againClosed() async throws {
        let phone = two()
        let store = await phone.launch()
        let closed = try await phone.closedAtEachWrite { try await store.add(home, username: "ana") }
        #expect(closed.count > 3)
        for phone in closed {
            #expect(await phone.launch().names == ["ana", "ben"])
            #expect(phone.vault.records.count == 2)
        }
    }

    @Test("R7: another name on the same server is another archive")
    func otherName() async throws {
        let store = await two().launch()
        try await store.add(home, username: "cleo")
        #expect(store.names == ["ana", "ben", "cleo"] && home.logouts.isEmpty)
    }

    @Test("R7: a share link is known by its token: two with one label are two rows, the same one again is one")
    func links() async throws {
        let phone = Phone()
        let store = await phone.launch()
        try await store.connect(home.url)
        try await store.signIn(token: "Hike-1")
        try await store.add(home, token: "Hike-2")
        #expect(store.names == ["token:Hike", "token:Hike"])
        try await store.add(home, token: "Hike-1")
        try await waitFor { home.logouts == ["viewer_auth=token:Hike#1"] }
        #expect(store.archives.count == 2 && store.openArchive == store.archives[0].id)
    }

    @Test("R7: what tells two logins apart")
    func identity() throws {
        func login(_ address: String, _ name: String?, _ role: StoredSession.Role = .viewer, token: String? = nil) throws -> StoredSession {
            StoredSession(server: try #require(ServerAddress.parse(address)).address, cookie: "c", cookieExpires: nil, username: name,
                          role: role, noDownload: false, linkFingerprint: token.map(StoredSession.fingerprint))
        }
        let ana = try login("https://a.example/tg", "ana")
        #expect(ana.isSameLogin(as: try login("https://A.example:443/tg/", "ana", .master)))
        for other in [try login("http://a.example/tg", "ana"), try login("https://a.example:8443/tg", "ana"),
                      try login("https://a.example", "ana"), try login("https://a.example/tg", "Ana"),
                      try login("https://a.example/tg", nil, .anonymous), try login("https://a.example/tg", "ana", .token, token: "x")] {
            #expect(!ana.isSameLogin(as: other), "\(other)")
        }
        let nameless = try login("https://a.example/tg", nil), link = try login("https://a.example/tg", "token:x", .token)
        #expect(!nameless.isSameLogin(as: nameless) && !link.isSameLogin(as: link), "what is not known equals nothing")
    }

    // MARK: - R8, signing out one

    @Test("R8: Sign Out ends the open one; the list of the others shows, also after a relaunch, and none opens by itself")
    func signOutOpen() async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        await store.signOut()
        #expect(store.phase == .archives && store.names == ["ben"] && !phone.hasFiles)
        #expect(home.logouts == ["viewer_auth=ana-saved"] && phone.vault.records.keys.sorted() == ["id-1"])
        #expect(await phone.launch().phase == .archives)
        #expect(work.mock.requests.isEmpty)
    }

    @Test("R8: a row is signed out without opening it, and only its server is asked")
    func signOutRow() async throws {
        let phone = two()
        let store = await phone.launch()
        let session = try #require(store.open)
        await store.signOut("id-1")
        #expect(work.mock.requests.map(\.path) == ["/api/logout"] && work.logouts == ["viewer_auth=ben-saved"])
        #expect(store.open == session && !session.client.hasEnded && store.names == ["ana"] && home.logouts.isEmpty)
        #expect(await phone.launch().names == ["ana"])
    }

    @Test("R8: an expired row and an open server need no server call")
    func signOutQuietly() async {
        let open = ArchiveServer(isOpen: true)
        let phone = Phone([home.saved("ana"), work.saved("ben", expires: .distantPast), open.saved("", role: .anonymous)])
        let store = await phone.launch()
        await store.signOut("id-1")
        await store.signOut("id-2")
        #expect(store.names == ["ana"] && work.mock.requests.isEmpty && open.mock.requests.isEmpty)
        #expect(phone.vault.records.keys.sorted() == ["id-0"] && store.signOutUnconfirmed.isEmpty)
    }

    @Test("R8: the answer counts for the archive that the question named, not for the one that is open by then")
    func signOutNamed() async throws {
        let store = await two().launch()
        let asked = try #require(store.open)
        await store.open("id-1")
        await SettingsModel().signOut(asked, using: store)
        #expect(store.openName == "ben" && store.names == ["ben"])
        #expect(home.logouts == ["viewer_auth=ana-saved"] && work.logouts.isEmpty)
    }

    @Test("R8: an app closed at any moment of a sign-out keeps the others, and never shows files of the one that is over")
    func signOutClosed() async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        let closed = try await phone.closedAtEachWrite { await store.signOut() }
        #expect(closed.count > 2)
        for (place, phone) in closed.enumerated() {
            let store = await phone.launch()
            // From the first write on it is over.
            #expect(place == 0 ? store.names == ["ana", "ben"] : store.phase == .archives && store.names == ["ben"])
            #expect(place == 0 || !phone.hasFiles && phone.vault.records.keys.sorted() == ["id-1"])
        }
    }

    @Test("R8: with others left, nothing of a signed-out archive stays to fill in, open or not, nor after a launch")
    func signOutForgets() async throws {
        for isOpen in [true, false] {
            let phone = two()
            phone.defaults.set(home.url, forKey: "lastServer")
            phone.defaults.set("ana", forKey: "lastUsername")
            let store = await phone.launch()
            if !isOpen { await store.sessionEnded() }
            await store.signOut("id-0")
            #expect(store.names == ["ben"])
            #expect(phone.defaults.string(forKey: "lastServer") == nil && phone.defaults.string(forKey: "lastUsername") == nil)
        }
        // Closed at any moment of it, the next launch finishes.
        let closing = two()
        let store = await closing.launch()
        for (place, phone) in try await closing.closedAtEachWrite(during: { await store.signOut() }).enumerated() where place > 0 {
            _ = await phone.launch()
            #expect(phone.defaults.string(forKey: "lastServer") == nil && phone.defaults.string(forKey: "lastUsername") == nil, "\(place)")
        }
        // An older version left them.
        let phone = Phone([work.saved("ben")], open: nil)
        phone.defaults.set(home.url, forKey: "lastServer")
        phone.defaults.set("ana", forKey: "lastUsername")
        phone.vault.refuse([.load])
        let front = await phone.launch()
        #expect(phone.defaults.string(forKey: "lastServer") == home.url, "it can be of the one that cannot be read")
        phone.vault.refuse([])
        front.returnToFront()
        #expect(phone.defaults.string(forKey: "lastServer") == nil && phone.defaults.string(forKey: "lastUsername") == nil)

        // Another one cannot be read, but they are of the one that goes.
        let locked = Phone([home.saved("ana"), work.saved("ben")], open: 1)
        locked.vault.refuse([.load], for: "id-0")
        let later = await locked.launch()
        locked.defaults.set(work.url, forKey: "lastServer")
        locked.defaults.set("ben", forKey: "lastUsername")
        await later.signOut("id-1")
        #expect(locked.defaults.string(forKey: "lastServer") == nil && locked.defaults.string(forKey: "lastUsername") == nil)
    }

    @Test("R8: a name does not stay for a share link or an open server at the same address, neither one that is left nor a new one")
    func nameBesideALink() async throws {
        let phone = Phone([home.saved("ana"), home.saved("token:Trip", role: .token)])
        let store = await phone.launch()
        #expect(store.lastUsername == "ana")
        await store.signOut()
        #expect(store.lastServer == home.url && phone.defaults.string(forKey: "lastUsername") == nil)

        let single = Phone([home.saved("ana")])
        let next = await single.launch()
        await next.signOut()
        #expect(next.lastUsername == "ana", "the last one's name stays for the next sign-in")
        try await next.connect(home.url)
        try await next.signIn(token: "Trip-1")
        #expect(next.lastServer == home.url && single.defaults.string(forKey: "lastUsername") == nil)

        // It takes the place of the account, while another archive cannot be read.
        let locked = Phone([work.saved("ben"), home.saved("ana", expires: .distantPast)], open: nil)
        locked.vault.refuse([.load], for: "id-0")
        let later = await locked.launch()
        locked.defaults.set(home.url, forKey: "lastServer")
        locked.defaults.set("ana", forKey: "lastUsername")
        await later.open("id-1")
        try await later.signIn(token: "Trip-2")
        #expect(later.lastServer == home.url && locked.defaults.string(forKey: "lastUsername") == nil)

        // The server has no login any more.
        let last = Phone([home.saved("ana")])
        let open = await last.launch()
        await open.signOut()
        home.special { $0.path == "/api/auth/check" ? .json(#"{"authenticated": true, "auth_required": false, "no_download": false}"#) : nil }
        try await open.connect(home.url)
        #expect(open.open?.stored.role == .anonymous)
        #expect(open.lastServer == home.url && last.defaults.string(forKey: "lastUsername") == nil)
    }

    @Test("R8: what an archive that is left fills in stays, and so does that of the last one")
    func signOutKeeps() async throws {
        // Another row goes, and the open one keeps its name as it was typed.
        let phone = two()
        let store = await phone.launch()
        phone.defaults.set("Ana", forKey: "lastUsername")
        await store.signOut("id-1")
        #expect(store.lastServer == home.url && store.lastUsername == "Ana")
        // The last one.
        await store.signOut()
        #expect(store.lastServer == home.url && store.lastUsername == "Ana")
        #expect(await phone.launch().lastUsername == "Ana")

        // One that cannot be read now can be the one that they belong to, until it can be read.
        let locked = Phone([home.saved("ana"), work.saved("ben")], open: 1)
        locked.vault.refuse([.load], for: "id-0")
        let later = await locked.launch()
        locked.defaults.set(home.url, forKey: "lastServer")
        locked.defaults.set("ana", forKey: "lastUsername")
        await later.signOut("id-1")
        #expect(later.lastServer == home.url && later.lastUsername == "ana")
        locked.vault.refuse([], for: "id-0")
        later.returnToFront()
        #expect(later.lastServer == home.url && later.lastUsername == "ana")

        // The same with both on one server: the name says that they are of the other one.
        let pair = Phone([home.saved("dora"), home.saved("cleo")], open: 1)
        pair.vault.refuse([.load], for: "id-0")
        let both = await pair.launch()
        pair.defaults.set(home.url, forKey: "lastServer")
        pair.defaults.set("dora", forKey: "lastUsername")
        await both.signOut("id-1")
        #expect(both.lastServer == home.url && both.lastUsername == "dora")

        // A login whose name the server never said can be the one that the name was typed for.
        let unnamed = StoredSession(server: home.address, cookie: "eve-saved", cookieExpires: nil, username: nil, role: .viewer,
                                    noDownload: false)
        let nameless = Phone([unnamed, work.saved("ben")], open: 1)
        let quiet = await nameless.launch()
        nameless.defaults.set(home.url, forKey: "lastServer")
        nameless.defaults.set("eve", forKey: "lastUsername")
        await quiet.signOut("id-1")
        #expect(quiet.lastServer == home.url && quiet.lastUsername == "eve")

        // Two logins on one server: the address is still in use, the name is not.
        let other = Phone([home.saved("cleo"), home.saved("dora")])
        let next = await other.launch()
        #expect(next.lastUsername == "cleo")
        await next.signOut()
        #expect(next.lastServer == home.url && next.lastUsername == nil)
    }

    // MARK: - R9, signing out of all

    @Test("R9: Sign Out of All ends each one; dead servers hold up nobody and all are named")
    func signOutOfAll() async throws {
        let dead = [ArchiveServer(), ArchiveServer()]
        for server in dead {
            server.special { _ in
                var answer = MockServer.Response.transportFailure(.timedOut)
                answer.delay = 1
                return answer
            }
        }
        let phone = Phone([home.saved("ana"), dead[0].saved("x"), work.saved("ben"), dead[1].saved("y")])
        let store = await phone.launch()
        try phone.leaveAFile()
        phone.defaults.set("ana", forKey: "lastUsername")
        await store.signOutOfAll()
        #expect(store.phase == .connect && store.archives.isEmpty && phone.vault.records.isEmpty && !phone.hasFiles)
        #expect(home.sessions.isEmpty && work.sessions.isEmpty)
        #expect(store.signOutUnconfirmed.map(\.server) == dead.map(\.address))
        let notice = try #require(store.signOutNotice)
        #expect(dead.allSatisfy { notice.contains($0.mock.host) } && !notice.contains(home.mock.host))
        #expect(store.lastServer == nil && store.lastUsername == nil)
        #expect(await phone.launch().phase == .connect)
    }

    @Test("R9: the servers are asked together, so one that does not answer keeps no other waiting")
    func together() async throws {
        let gate = MockServer.Gate()
        home.special { request in
            guard request.path == "/api/logout" else { return nil }
            var answer = MockServer.Response.json(#"{"success": true}"#)
            answer.gate = gate
            return answer
        }
        let store = await two().launch()
        let all = Task { await store.signOutOfAll() }
        try await waitFor { work.logouts.count == 1 && home.logouts.count == 1 }
        #expect(store.phase == .connect, "the screen waits for the servers")
        gate.open()
        await all.value
        #expect(store.signOutUnconfirmed.isEmpty)
    }

    @Test("R9: when the one write fails, nobody is signed out and the app says so")
    func signOutOfAllFails() async throws {
        let phone = two()
        let store = await phone.launch()
        let session = try #require(store.open)
        phone.defaults.refuses = [ArchiveList.key]
        await store.signOutOfAll()
        #expect(store.problem == .notSignedOut && store.open == session && store.names == ["ana", "ben"])
        #expect(phone.vault.records.count == 2 && home.logouts.isEmpty && work.logouts.isEmpty && store.lastServer != nil)
    }

    @Test("R9: an app closed right after that write brings none back")
    func signOutOfAllClosed() async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        phone.defaults.set("ana", forKey: "lastUsername")
        let closed = try await phone.closedAtEachWrite { await store.signOutOfAll() }
        for (place, phone) in closed.enumerated() {
            let store = await phone.launch()
            #expect(place == 0 ? store.names == ["ana", "ben"] : store.phase == .connect && store.archives.isEmpty)
            #expect(place == 0 || phone.vault.records.isEmpty && !phone.hasFiles)
            #expect(place == 0 || store.lastServer == nil && store.lastUsername == nil, "the address or the name stays")
        }
    }

    // MARK: - R10, a deletion that fails

    @Test("R10: a login that was signed out never opens again when its record stays, and the others are not held up",
          arguments: [true, false])
    func undeleted(isOpen: Bool) async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben")], open: isOpen ? 0 : 1)
        let store = await phone.launch()
        phone.vault.refuse([.delete], for: "id-0")
        await store.signOut("id-0")
        await store.open("id-1")
        #expect(store.openName == "ben" && store.names == ["ben"])
        let asked = home.mock.requests.count
        for _ in 0..<2 {
            let next = await phone.launch()
            #expect(next.openName == "ben" && next.names == ["ben"])
        }
        #expect(phone.vault.records["id-0"] != nil)
        phone.vault.refuse([], for: "id-0")
        #expect(await phone.launch().names == ["ben"])
        #expect(phone.vault.records.keys.sorted() == ["id-1"] && home.mock.requests.count == asked)
    }

    // MARK: - R11, a new install

    @Test("R11: after a reinstall every login of the old install is ended and deleted before anything opens")
    func reinstalled() async throws {
        let phone = two()
        phone.defaults.removeObject(forKey: "installMarker")
        phone.defaults.removeObject(forKey: ArchiveList.key)
        phone.vault.refuse([.delete], for: "id-0")
        #expect(await phone.launch().phase == .connect)
        #expect(home.logouts.count == 1 && work.logouts.count == 1)
        #expect(phone.vault.records.keys.sorted() == ["id-0"], "one that stays keeps the others")
        phone.vault.refuse([], for: "id-0")
        let store = await phone.launch()
        #expect(store.phase == .connect && store.archives.isEmpty && phone.vault.records.isEmpty)
    }

    // MARK: - R12, a share link

    @Test("R12: a link pasted into the add flow leads to its server's sign-in, and the open archive stays")
    func pastedLink() async throws {
        let store = await two().launch()
        let session = try #require(store.open), new = ArchiveServer()
        store.startAdding()
        try await store.connect(new.url + "/#token=Hike-1")
        #expect(store.adding == .signIn(new.address, prefilledToken: "Hike-1", reason: nil, row: nil))
        #expect(store.open == session && new.sessions.isEmpty)
        try await store.signIn(token: "Hike-1")
        #expect(store.openName == "token:Hike" && store.archives.count == 3)
    }

    // MARK: - R13, the demo

    @Test("R13: the demo opens only where no archive is open, is never saved, and leads back to the list")
    func demo() async throws {
        let phone = two()
        let store = await phone.launch()
        await #expect(throws: SessionError.busy) { try await store.startDemo() }
        await store.signOut()
        store.startAdding()
        await #expect(throws: SessionError.busy) { try await store.startDemo() }
        store.cancelAdding()
        try await store.startDemo()
        #expect(store.open?.isDemo == true && store.openArchive == nil && store.names == ["ben"])
        store.startAdding()
        #expect(store.adding == nil)
        #expect(await phone.launch().phase == .archives, "a relaunch in the demo")
        await store.signOut()
        #expect(store.phase == .archives && store.names == ["ben"] && work.mock.requests.isEmpty)
    }

    // MARK: - R14, open servers

    @Test("R14: a server without a login is one row, added twice or not, and Disconnect removes it")
    func openServer() async throws {
        let open = ArchiveServer(isOpen: true), phone = two()
        let store = await phone.launch()
        for _ in 0..<2 {
            store.startAdding()
            try await store.connect(open.url)
            #expect(store.archives.count == 3 && store.open?.stored.role == .anonymous && store.adding == nil)
        }
        #expect(await phone.launch().open?.stored.role == .anonymous)
        await store.signOut()
        #expect(store.names == ["ana", "ben"] && open.logouts.isEmpty && phone.vault.records.count == 2)
    }

    // MARK: - R15, downloads

    @Test("R15: downloads are off from the first moment until the server allows them, and the answer goes into the record",
          arguments: [true, false])
    func policy(isOff: Bool) async throws {
        // What the record says is the opposite of what the server says now.
        let phone = Phone([home.saved("ana"), work.saved("ben", noDownload: !isOff)])
        let store = await phone.launch()
        #expect(store.open?.noDownload == false)
        let gate = MockServer.Gate()
        work.special { _ in
            var answer = MockServer.Response.json(#"{"authenticated": true, "auth_required": true, "no_download": \#(isOff)}"#)
            answer.gate = gate
            return answer
        }
        let change = Task { await store.open("id-1") }
        try await waitFor { work.checks == 1 }
        #expect(store.openName == "ben" && store.open?.noDownload == true)
        gate.open()
        await change.value
        #expect(store.open?.noDownload == isOff && phone.vault.records["id-1"]?.noDownload == isOff)
        #expect(phone.vault.records["id-0"]?.noDownload == false)
        await store.open("id-0")
        #expect(store.open?.noDownload == false)
    }

    @Test("R15: an archive that opened without a connection asks again by itself, and downloads come back then")
    func policyLater() async throws {
        let phone = two()
        let isDown = Mutex(true)
        home.special { _ in isDown.withLock { $0 } ? .transportFailure(.timedOut) : nil }
        let store = await phone.launch()
        #expect(store.open?.noDownload == true && store.connectionProblem != nil)
        try await waitFor { home.checks > 2 }
        #expect(store.open?.noDownload == true)
        isDown.withLock { $0 = false }
        try await waitFor { store.open?.noDownload == false }
        #expect(store.connectionProblem == nil)
        let checks = home.checks
        try await Task.sleep(for: .milliseconds(300))
        #expect(home.checks == checks, "it asks on and on")
    }

    // MARK: - R16, the server's limit

    @Test("R16: a session that the server ended for a newer one is R5, and the app signs in by itself never")
    func limit() async throws {
        let store = await two().launch()
        home.end("ana-saved")
        await #expect(throws: APIError.unauthorized) { try await #require(store.open).client.data(for: .stats) }
        await store.sessionEnded(store.open?.client)
        #expect(store.phase == .signIn(home.address, prefilledToken: nil, reason: .ended) && store.names == ["ana", "ben"])
        #expect(home.mock.requests(to: "/api/login").isEmpty && work.mock.requests.isEmpty)
    }

    // MARK: - The words

    @Test("No two rows read the same, in the list, on the button and in a question")
    func texts() throws {
        let first = Date(timeIntervalSince1970: 1_790_000_000)
        func saved(_ address: String, _ name: String?, _ role: StoredSession.Role = .viewer, after seconds: Double = 0) throws -> SavedArchive {
            var login = StoredSession(server: try #require(ServerAddress.parse(address)).address, cookie: "c", cookieExpires: nil,
                                      username: name, role: role, noDownload: false)
            login.added = first.addingTimeInterval(seconds)
            return SavedArchive(id: UUID().uuidString, record: login)
        }
        let alone = try saved("https://a.example:8443", "token:Hike", .token)
        let text = try #require(ArchiveText.all([alone])[alone.id])
        #expect(text.title == "a.example:8443" && text.detail.contains("Hike") && !text.detail.contains("token:"))
        #expect(text.extra == nil && text.short == "Hike")

        let many = [
            try saved("https://a.example", "ana"), try saved("https://b.example", "ana"),
            try saved("https://a.example/one", "ana"), try saved("https://a.example/two", "ana"),
            try saved("https://c.example", "token:Hike", .token), try saved("https://c.example", "token:Hike", .token, after: 5),
            try saved("https://c.example", "token:Hike", .token, after: 5),
            try saved("https://c.example", "token:Hike", .token, after: 200_000), try saved("https://d.example", nil, .anonymous),
            try saved("https://d.example", "ana", .master), SavedArchive(id: "x", record: nil), SavedArchive(id: "y", record: nil),
        ]
        let texts = ArchiveText.all(many)
        #expect(texts.count == many.count)
        #expect(Set(texts.values.map(\.lines)).count == many.count)
        #expect(Set(texts.values.map(\.short)).count == many.count, "\(texts.values.map(\.short).sorted())")
        #expect(Set(texts.values.map(\.name)).count == many.count, "\(texts.values.map(\.name).sorted())")
        #expect(texts[many[8].id]?.short == "d.example" && texts[many[1].id]?.short.contains("b.example") == true)
    }

    @Test("The button says what tells two archives with one name apart, and nothing longer", arguments: [
        (["https://a.example/one", "https://a.example/two"], ["/one", "/two"]),
        (["https://a.example:8443/tg", "https://a.example:9443/tg"], [":8443", ":9443"]),
        (["https://a.example", "https://a.example/two"], ["a.example", "/two"]),
        (["https://a.example/tg", "https://b.example/tg"], ["a.example", "b.example"]),
        (["https://a.example/one", "https://a.example/two", "https://b.example/one"], ["a.example/one", "/two", "b.example"]),
    ])
    func marks(addresses: [String], marks: [String]) throws {
        let saved = try addresses.map {
            SavedArchive(id: $0, record: StoredSession(server: try #require(ServerAddress.parse($0)).address, cookie: "c",
                                                       cookieExpires: nil, username: "ana", role: .viewer, noDownload: false))
        }
        let texts = ArchiveText.all(saved)
        #expect(addresses.map { texts[$0]?.mark } == marks)
        #expect(addresses.allSatisfy { texts[$0]?.lead == "ana" })
    }

    @Test("A row adds no sign-out of its own to the one that the list offers VoiceOver")
    func oneSignOutAction() async throws {
        let store = await two().launch()
        let screen = try HostedScreen(Form { ArchiveRows(archives: store.archives) { _ in } }.environment(store))
        func rows() -> [NSObject] {
            screen.elements.filter { row in ["ana", "ben"].contains { row.accessibilityLabel?.contains("\($0) · ") == true } }
        }
        #expect(await screen.wait { _ in rows().count == 2 }, "\(rows())")
        #expect(rows().allSatisfy { ($0.accessibilityCustomActions ?? []).isEmpty })
    }

    @Test("The button on Chats shows a name of ten letters whole, and a long one ends inside the bar")
    func switcherName() async throws {
        let long = String(repeating: "marinaclub", count: 8)
        for (name, isWhole, folders) in [("marinaclub", true, false), ("marinaclub", true, true), (long, false, false), (long, false, true)] {
            home.special {
                switch $0.path {
                // Without a list of chats the folders are not shown either.
                case "/api/chats": .json(#"{"chats": [], "has_more": false}"#)
                case "/api/folders" where folders: .json(#"{"folders": [{"id": 1, "title": "Work", "emoticon": null}]}"#)
                default: nil
                }
            }
            let phone = Phone([home.saved(name), work.saved("ben")])
            let store = await phone.launch()
            let screen = try HostedScreen(ChatListView(session: try #require(store.open)).environment(store))
            func button() -> CGRect? {
                screen.element { $0 == String(localized: "archives.switch.open \(name)") }?.accessibilityFrame
            }
            #expect(await screen.waitUntilItStays { _ in button().map { $0.width > 0 } ?? false }, "no button")
            if folders { #expect(await screen.wait { $0.element(String(localized: "chats.folders")) != nil }, "no folder button") }
            #expect(await screen.waitUntilItStays { _ in button().map { $0.width > 0 } ?? false }, "the folder button drove it out")
            let frame = try #require(button())
            let font = UIFont.preferredFont(forTextStyle: .subheadline)
            let words = (name as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: font.pointSize, weight: .semibold)]).width
            if isWhole { #expect(frame.width >= words + 8, "\(frame) for \(words) points of name") }
            #expect(frame.minX >= 0 && frame.maxX <= screen.window.bounds.width - 16, "\(frame)")
            #expect(isWhole || frame.width > (UIDevice.current.userInterfaceIdiom == .pad ? 120 : 200), "a long name does not use the free width: \(frame)")
        }
    }

    @Test("A long mark on the button leaves the name whole, and a short one stays whole", arguments: [
        (DynamicTypeSize.large, 170, 78), (.large, 240, 78), (.accessibility2, 240, 130),
    ])
    func nameIsNotCut(size: DynamicTypeSize, width: Int, name: Int) throws {
        /// The part of the button from `start` on, `count` points wide.
        func part(_ lead: String, _ mark: String?, _ edge: Alignment, from start: Int, count: Int) throws -> [UInt8] {
            let text = ArchiveText(title: "", detail: "", extra: nil, lead: lead, mark: mark, name: "")
            let label = SwitcherLabel(text: text).frame(width: CGFloat(width), height: 80, alignment: edge).dynamicTypeSize(size)
            let renderer = ImageRenderer(content: label)
            renderer.scale = 1
            let image = try #require(renderer.cgImage?.cropping(to: CGRect(x: start, y: 0, width: count, height: 80)))
            var pixels = [UInt8](repeating: 0, count: count * 80)
            let context = try #require(CGContext(data: &pixels, width: count, height: 80, bitsPerComponent: 8, bytesPerRow: count,
                                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: count, height: 80))
            context.draw(image, in: CGRect(x: 0, y: 0, width: count, height: 80))
            return pixels
        }
        let alone = try part("Hike photos", nil, .leading, from: 0, count: name)
        #expect(Set(alone).count > 1, "something is drawn")
        for mark in ["Added Dec 28, 2026 at 12:33:09 PM", "Añadido: 28 dic 2026, 13:01:22"] {
            #expect(try part("Hike photos", mark, .leading, from: 0, count: name) == alone, "the name is cut for \(mark)")
        }
        let end = width - 60
        #expect(try part("Hike photos of the summer", ":28712", .trailing, from: end, count: 60) == part("", ":28712", .trailing, from: end, count: 60))
    }

    @Test("A long name on the button gives way to what tells two apart, at every text size",
          arguments: [(DynamicTypeSize.large, 40), (.accessibility1, 60), (.accessibility5, 110)])
    func markIsNotCut(size: DynamicTypeSize, width: Int) throws {
        // The right end of the button, where the mark and the arrows are.
        func end(_ lead: String, _ mark: String) throws -> [UInt8] {
            let text = ArchiveText(title: "", detail: "", extra: nil, lead: lead, mark: mark, name: "")
            let label = SwitcherLabel(text: text).frame(width: 240, height: 80, alignment: .trailing).dynamicTypeSize(size)
            let renderer = ImageRenderer(content: label)
            renderer.scale = 1
            let image = try #require(renderer.cgImage?.cropping(to: CGRect(x: 240 - width, y: 0, width: width, height: 80)))
            var pixels = [UInt8](repeating: 0, count: width * 80)
            let context = try #require(CGContext(data: &pixels, width: width, height: 80, bitsPerComponent: 8, bytesPerRow: width,
                                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: 80))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: 80))
            return pixels
        }
        let short = try end("", "/two")
        #expect(Set(short).count > 1, "something is drawn")
        #expect(try end("a-name-that-is-far-too-long-for-the-button", "/two") == short)
        #expect(try end("", "/one") != short)
    }
}
