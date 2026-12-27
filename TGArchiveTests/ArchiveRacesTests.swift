import Foundation
import SwiftUI
import Testing
@testable import TGArchive

/// What goes wrong only at a bad moment: a tap that is late, storage that fails halfway, a server that leaves something out.
@MainActor
@Suite("Several archives at a bad moment")
struct ArchiveRacesTests {
    private let home = ArchiveServer(), work = ArchiveServer()

    private func two() -> Phone { Phone([home.saved("ana"), work.saved("ben")]) }

    // MARK: - Sign-in forms

    @Test("R3: a login typed for one archive never reaches the server of another that opened meanwhile", arguments: [false, true])
    func formOfAnother(withLink: Bool) async throws {
        let phone = Phone([home.saved("ana", expires: .distantPast), work.saved("ben")])
        let store = await phone.launch()
        let form = SignInModel(prefilledToken: withLink ? "Hike-1" : nil, username: "ana",
                               form: .init(server: home.address, row: "id-0"))
        form.password = "right"
        // The tap on Sign In is worked off once the other one shows.
        await store.open("id-1")
        await form.submit(using: store)
        #expect(work.mock.requests.allSatisfy { $0.method == "GET" } && home.mock.requests.isEmpty)
        #expect(store.openName == "ben" && phone.vault.records.count == 2 && store.names == ["ana", "ben"])
    }

    @Test("R3: a sign-in that is on its way when another archive is opened saves nothing, and its session ends")
    func overtakenSignIn() async throws {
        let phone = Phone([home.saved("ana", expires: .distantPast), work.saved("ben")])
        let store = await phone.launch()
        let gate = MockServer.Gate()
        home.special { request in
            guard request.path == "/api/login" else { return nil }
            var answer = MockServer.Response.json(#"{"success": true}"#, headers: ["Set-Cookie": "viewer_auth=late; Path=/"])
            answer.gate = gate
            return answer
        }
        let late = Task { try await store.signIn(username: "ana", password: "right", from: .init(server: home.address, row: "id-0")) }
        try await waitFor { home.mock.requests(to: "/api/login").count == 1 }
        await store.open("id-1")
        gate.open()
        await #expect(throws: SessionError.self) { try await late.value }
        #expect(store.openName == "ben" && home.logouts == ["viewer_auth=late"])
        #expect(phone.vault.records["id-0"]?.cookie == nil && phone.vault.records.count == 2)
        #expect(work.mock.requests(to: "/api/login").isEmpty)
    }

    @Test("R6: a cancel that comes once the new login is saved is too late, and list, screen and server agree")
    func lateCancel() async throws {
        let phone = two()
        let store = await phone.launch()
        let new = ArchiveServer()
        // It waits here with the login saved and the old archive on its way out.
        let gate = MockServer.Gate()
        store.addStopStep { while !gate.isOpen { try? await Task.sleep(for: .milliseconds(5)) } }
        let add = Task { try await store.add(new, username: "cleo") }
        try await waitFor { store.phase == .restoring }
        #expect(phone.vault.records.count == 3)
        store.cancelAdding()
        gate.open()
        try await add.value
        #expect(store.openName == "cleo" && store.adding == nil && store.names == ["ana", "ben", "cleo"])
        #expect(new.sessions == ["cleo#1"] && new.logouts.isEmpty && phone.list?.open == store.openArchive)
    }

    @Test("R8: a sign-out of the archive that is just opening leads to the list, not to an archive that is over")
    func signOutWhileItOpens() async throws {
        let phone = two()
        let store = await phone.launch()
        let gate = MockServer.Gate()
        store.addStopStep { while !gate.isOpen { try? await Task.sleep(for: .milliseconds(5)) } }
        let change = Task { await store.open("id-1") }
        try await waitFor { store.phase == .restoring }
        await store.signOut("id-1")
        gate.open()
        await change.value
        #expect(store.phase == .archives && store.names == ["ana"] && work.sessions.isEmpty)
    }

    @Test("R6: an add that fails changes neither the remembered address nor the name")
    func remembered() async throws {
        let phone = two()
        let store = await phone.launch()
        #expect(store.lastServer == home.url && store.lastUsername == "ana")
        store.startAdding()
        try await store.connect(work.url)
        await #expect(throws: SessionError.wrongCredentials) { try await store.signIn(username: "cleo", password: "wrong") }
        phone.defaults.refuses = [ArchiveList.key]
        await #expect(throws: SessionError.notSaved) { try await store.signIn(username: "cleo", password: "right") }
        store.cancelAdding()
        #expect(store.lastServer == home.url && store.lastUsername == "ana")
    }

    // MARK: - Storage that fails

    @Test("R10: a damaged list brings back no login that was signed out, and opens nothing by itself")
    func damagedList() async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben"), work.saved("cleo")])
        let store = await phone.launch()
        phone.vault.refuse([.delete], for: "id-0")
        await store.signOut()
        #expect(phone.vault.records["id-0"]?.cookie == "ana-saved")
        for _ in 0..<2 {
            phone.defaults.set(Data("damaged".utf8), forKey: ArchiveList.key)
            let next = await phone.launch()
            #expect(next.phase == .archives && Set(next.names) == ["ben", "cleo"])
        }
        phone.vault.refuse([], for: "id-0")
        #expect(Set(await phone.launch().names) == ["ben", "cleo"])
        #expect(phone.vault.records.count == 2 && work.mock.requests.isEmpty)
    }

    @Test("R10: a damaged list that cannot be written again at once loses no archive and no deletion")
    func damagedListAndFailedWrite() async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben"), work.saved("cleo")])
        let store = await phone.launch()
        phone.vault.refuse([.delete], for: "id-0")
        await store.signOut()
        phone.defaults.set(Data("damaged".utf8), forKey: ArchiveList.key)
        phone.defaults.refuses = [ArchiveList.key]
        let next = await phone.launch()
        #expect(next.phase == .archives && Set(next.names) == ["ben", "cleo"])
        phone.defaults.refuses = []
        try await next.add(home, username: "dora")
        let last = await phone.launch()
        #expect(Set(last.names) == ["ben", "cleo", "dora"] && last.openName == "dora")
        #expect(phone.list?.over == ["id-0"])
        phone.vault.refuse([], for: "id-0")
        _ = await phone.launch()
        #expect(phone.vault.records["id-0"] == nil && phone.vault.records.count == 3)
    }

    @Test("R5: a login that ended does not open again while its cookie cannot be deleted")
    func cookieStays() async throws {
        let phone = two()
        let store = await phone.launch()
        phone.vault.refuse([.save], for: "id-0")
        await store.sessionEnded()
        #expect(phone.vault.records["id-0"]?.cookie == "ana-saved")
        let asked = home.mock.requests.count
        await store.open("id-1")
        await store.open("id-0")
        #expect(store.openName == "ben" && store.adding == .signIn(home.address, prefilledToken: nil, reason: .ended, row: "id-0"))
        await phone.launch().open("id-0")
        #expect(await phone.launch().openName == "ben")
        #expect(home.mock.requests.count == asked, "the dead login was sent")
        phone.vault.refuse([], for: "id-0")
        _ = await phone.launch()
        #expect(phone.vault.records["id-0"]?.cookie == nil && phone.vault.records["id-0"] != nil)
    }

    @Test("R1: a login that could not be read at the launch works like any other once it can", arguments: ["open", "all", "front"])
    func readLater(then what: String) async throws {
        let phone = two()
        phone.vault.refuse([.load])
        let store = await phone.launch()
        #expect(store.phase == .archives && store.names == [nil, nil])
        #expect(ArchiveText.all(store.archives).values.allSatisfy { !$0.title.isEmpty })
        phone.vault.refuse([])
        switch what {
        case "open":
            await store.open("id-0")
            #expect(store.openName == "ana")
            home.end("ana-saved")
            await store.sessionEnded(store.open?.client)
            #expect(store.phase == .signIn(home.address, prefilledToken: nil, reason: .ended))
            #expect(phone.vault.records["id-0"]?.cookie == nil)
        case "all":
            await store.signOutOfAll()
            #expect(store.phase == .connect && home.sessions.isEmpty && work.sessions.isEmpty && store.signOutUnconfirmed.isEmpty)
        default:
            store.returnToFront()
            #expect(store.names == ["ana", "ben"])
        }
    }

    // MARK: - Servers and clocks

    @Test("R15: a server that says nothing about downloads has not allowed them")
    func silentPolicy() async throws {
        let phone = two()
        home.special { request in
            request.path == "/api/auth/check" ? .json(#"{"authenticated": true, "auth_required": true, "username": "ana", "role": "viewer"}"#) : nil
        }
        let store = await phone.launch()
        #expect(store.openName == "ana" && store.open?.noDownload == true)
        try await store.add(home, username: "ana")
        #expect(store.open?.noDownload == true)
    }

    @Test("R5: a cookie that expired while the archive was open is not sent for a sign-out", arguments: [true, false])
    func expiredWhileOpen(signsOutOfAll: Bool) async throws {
        let end = Date().addingTimeInterval(0.5)
        let vault = Phone([home.saved("ana", expires: end), work.saved("ben")])
        let store = SessionStore(vault: vault.vault, defaults: vault.defaults, configuration: MockServer.configuration(),
                                 cache: vault.cache, files: vault.files)
        await store.restore()
        #expect(store.openName == "ana")
        try await Task.sleep(for: .milliseconds(600))
        if signsOutOfAll { await store.signOutOfAll() } else { await store.signOut() }
        #expect(home.logouts.isEmpty && store.signOutUnconfirmed.isEmpty && !store.names.contains("ana"))
    }

    @Test("R5: a row says \"Sign in again\" from the moment that its cookie expires, while it shows")
    func expiresInSight() async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben", expires: Date().addingTimeInterval(4))], open: nil)
        let store = SessionStore(vault: phone.vault, defaults: phone.defaults, configuration: MockServer.configuration(),
                                 cache: phone.cache, files: phone.files)
        await store.restore()
        let screen = try HostedScreen(ArchivesView().environment(store))
        let host = work.mock.host, state = String(localized: "archives.state.signInAgain")
        #expect(await screen.wait { $0.element { $0.contains(host) } != nil })
        #expect(screen.element { $0.contains(host) }?.accessibilityValue != state)
        #expect(await screen.wait { $0.element { $0.contains(host) }?.accessibilityValue == state })
        #expect(work.mock.requests.isEmpty)
    }

    @Test("R9: two archives of one server are told apart in the notice, with the words of their rows")
    func noticeNames() async throws {
        for server in [home, work] {
            server.special { $0.path == "/api/logout" ? .transportFailure(.timedOut) : nil }
        }
        let store = await Phone([home.saved("ana"), home.saved("ben"), work.saved("cleo")]).launch()
        let rows = ArchiveText.all(store.archives)
        await store.signOut("id-1")
        #expect(store.signOutNotice == String(localized: "archives.unconfirmed.one \(rows["id-1"]!.lines.joined(separator: " · "))"))
        await store.signOutOfAll()
        let notice = try #require(store.signOutNotice)
        #expect(["id-0", "id-2"].allSatisfy { notice.contains(rows[$0]!.lines.joined(separator: " · ")) } && !notice.contains("ben"))
    }

    @Test("R13: a demo archive that cannot be read gives an error to every screen, and no crash")
    func noDemo() {
        let empty = DemoArchive(bundle: Bundle(for: MemoryVault.self))
        for path in [["api", "chats"], ["api", "stats"], ["api", "folders"], ["api", "chats", "x", "messages"]] {
            #expect(empty.respond(method: "GET", path: path, query: [:]).status == 404)
        }
    }

    @Test("The sign-in form promises nothing about other sessions, and both languages say the same", arguments: [
        ("en", "Archive TG keeps one session for each archive and asks its server to end it when you sign out."),
        ("es", "Archive TG mantiene una sesión por cada archivo de chats y pide al servidor que la cierre cuando cierras sesión."),
    ])
    func footer(language: String, text: String) throws {
        let folder = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        #expect(try #require(Bundle(path: folder)).localizedString(forKey: "signin.footer.session", value: nil, table: nil) == text)
    }
}
