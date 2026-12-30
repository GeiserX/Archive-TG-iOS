import Foundation
import SwiftUI
import Synchronization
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

    @Test("R10: with a damaged list every archive asks for a new sign-in, so none that was signed out can open again")
    func damagedList() async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben"), work.saved("cleo")])
        phone.vault.refuse([.delete], for: "id-0")
        await phone.launch().signOut()
        #expect(phone.vault.records["id-0"]?.cookie == "ana-saved")
        let asked = home.mock.requests.count
        phone.defaults.set(Data("damaged".utf8), forKey: ArchiveList.key)
        for _ in 0..<2 {
            let store = await phone.launch()
            #expect(store.phase == .archives && Set(store.names) == ["ana", "ben", "cleo"])
            for archive in store.archives {
                #expect(archive.needsSignIn(at: phone.now))
                await store.open(archive.id)
                #expect(store.open == nil && store.signInArchive == archive)
            }
            #expect(phone.vault.records.values.allSatisfy { $0.cookie == nil })
        }
        #expect(home.mock.requests.count == asked && work.mock.requests.isEmpty)
    }

    @Test("R10: a damaged list is made again in one write, so an app closed at any moment of it loses no archive")
    func damagedListClosed() async throws {
        let open = ArchiveServer(isOpen: true)
        let phone = Phone([home.saved("ana"), work.saved("ben"), open.saved("", role: .anonymous)])
        phone.defaults.set(Data("damaged".utf8), forKey: ArchiveList.key)
        phone.vault.refuse([.load], for: "id-1")
        let closed = try await phone.closedAtEachWrite { #expect(await phone.launch().archives.count == 3) }
        #expect(closed.count > 2)
        for phone in closed + [phone] {
            phone.vault.refuse([], for: "id-1")
            let store = await phone.launch()
            #expect(store.phase == .archives && Set(store.archives.map(\.id)) == ["id-0", "id-1", "id-2"])
            #expect(store.archives.allSatisfy { $0.needsSignIn(at: phone.now) })
            await store.open("id-2")
            // A server without a login needs none, as it says when it is asked.
            try await waitFor { store.openArchive == "id-2" }
        }
    }

    @Test("R10: a damaged list whose logins cannot even be counted waits for them, also when one is added meanwhile",
          arguments: [true, false])
    func damagedListLater(isWritten: Bool) async throws {
        let phone = two()
        phone.defaults.set(Data("damaged".utf8), forKey: ArchiveList.key)
        phone.vault.refuse([.names])
        if !isWritten { phone.defaults.refuses = [ArchiveList.key] }
        let store = await phone.launch()
        #expect(store.phase == .connect)
        phone.defaults.refuses = []
        try await store.connect(work.url)
        try await store.signIn(username: "cleo", password: "right")
        phone.vault.refuse([])
        for _ in 0..<2 {
            let next = await phone.launch()
            #expect(Set(next.names) == ["ana", "ben", "cleo"] && next.openName == "cleo")
        }
    }

    @Test("R8: a sign-out counts once the list is written or the record is gone; with neither the login stays and the app says so",
          arguments: ["list", "record", "both"], [true, false])
    func signOutNotWritten(refused: String, isOpen: Bool) async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben")], open: isOpen ? 0 : 1)
        let store = await phone.launch()
        if refused != "record" { phone.defaults.refuses = [ArchiveList.key] }
        if refused != "list" { phone.vault.refuse([.delete], for: "id-0") }
        let session = store.open
        await store.signOut("id-0")
        if refused == "both" {
            #expect(store.problem == .notSignedOut && store.open == session && store.names == ["ana", "ben"])
            #expect(home.logouts.isEmpty && home.sessions == ["ana-saved"])
        } else {
            #expect(store.problem == nil && store.names == ["ben"] && home.sessions.isEmpty)
        }
        let asked = home.mock.requests.count
        for refuses in [phone.defaults.refuses, []] where refused != "both" {
            phone.defaults.refuses = refuses
            let next = await phone.launch()
            #expect(next.names == ["ben"] && next.openName == (isOpen ? nil : "ben"))
        }
        #expect(home.mock.requests.count == asked)
    }

    @Test("R6: a list that was written but not given back costs neither the old login nor the new one", arguments: ["ana", "cleo"])
    func unsureAdd(name: String) async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        store.startAdding()
        try await store.connect(home.url)
        phone.defaults.hides = [ArchiveList.key]
        await #expect(throws: SessionError.notSaved) { try await store.signIn(username: name, password: "right") }
        #expect(store.openArchive == "id-0" && store.archives.count == 2 && phone.hasFiles)
        #expect(phone.vault.records.count == 3 && Set(home.sessions) == ["ana-saved", "\(name)#1"] && home.logouts.isEmpty)
        phone.defaults.hides = []
        let next = await phone.launch()
        #expect(next.open?.stored.cookie == "\(name)#1" && !phone.hasFiles)
        #expect(next.names == (name == "ana" ? ["ana", "ben"] : ["ana", "ben", "cleo"]))
    }

    @Test("R3: a switch whose write is not given back closes nothing, and the next launch goes by the list, files and all",
          arguments: [true, false])
    func unsureSwitch(lands: Bool) async throws {
        let phone = two()
        let store = await phone.launch()
        try phone.leaveAFile()
        let session = try #require(store.open)
        if lands { phone.defaults.hides = [ArchiveList.key] } else { phone.defaults.refuses = [ArchiveList.key] }
        await store.open("id-1")
        #expect(store.open == session && store.problem == .unreadable && phone.hasFiles && !session.client.hasEnded)
        (phone.defaults.hides, phone.defaults.refuses) = ([], [])
        let next = await phone.launch()
        #expect(next.openName == (lands ? "ben" : "ana") && phone.hasFiles == !lands && phone.vault.records.count == 2)
    }

    @Test("R9: the remembered address and name wait for the list, and are gone with one that cannot be read")
    func rememberedAfterTheList() async throws {
        let phone = two()
        _ = await phone.launch()
        let store = phone.store()
        #expect(store.lastServer == nil && store.lastUsername == nil)
        await store.restore()
        #expect(store.lastServer == home.url && store.lastUsername == "ana")
        phone.defaults.set(Data("damaged".utf8), forKey: ArchiveList.key)
        for _ in 0..<2 {
            let next = await phone.launch()
            #expect(next.lastServer == nil && next.lastUsername == nil)
        }
    }

    @Test("R6: an add that failed never comes back, also when its record cannot be deleted at first")
    func failedAddStaysAway() async throws {
        let phone = two()
        let store = await phone.launch()
        let new = ArchiveServer()
        store.startAdding()
        try await store.connect(new.url)
        phone.defaults.refuses = [ArchiveList.key]
        phone.vault.refuse([.delete])
        await #expect(throws: SessionError.notSaved) { try await store.signIn(username: "cleo", password: "right") }
        #expect(phone.vault.records.count == 3 && new.sessions.isEmpty)
        phone.defaults.refuses = []
        for _ in 0..<2 { #expect(await phone.launch().names == ["ana", "ben"]) }
        phone.vault.refuse([])
        _ = await phone.launch()
        #expect(phone.vault.records.keys.sorted() == ["id-0", "id-1"])
    }

    @Test("R7: a replacement that was cut off never becomes a second row, also when its record cannot be read at first")
    func cutOffReplacement() async throws {
        let phone = two()
        let store = await phone.launch()
        for phone in try await phone.closedAtEachWrite(during: { try await store.add(home, username: "ana") }) {
            for id in phone.vault.records.keys where phone.list?.ids.contains(id) == false { phone.vault.refuse([.load], for: id) }
            #expect(await phone.launch().archives.count == 2)
            for id in phone.vault.records.keys { phone.vault.refuse([], for: id) }
            #expect(await phone.launch().names == ["ana", "ben"])
            #expect(phone.vault.records.count == 2)
        }
    }

    @Test("R2: an update that was cut off, and then met a Keychain that gave nothing, still ends with the archive open")
    func cutOffUpdate() async throws {
        let phone = Phone(MemoryVault(home.saved("ana", id: "one")))
        phone.defaults.set("one", forKey: "currentLogin")
        for phone in try await phone.closedAtEachWrite(during: { _ = await phone.launch() }) {
            phone.vault.refuse([.load, .names])
            #expect(await phone.launch().open == nil)
            phone.vault.refuse([])
            #expect(await phone.launch().openName == "ana" && phone.vault.records.count == 1)
        }
    }

    /// A phone right after the update from the version with one login.
    private func updated(id: String?) -> Phone {
        let phone = Phone(MemoryVault(home.saved("ana", id: id)))
        if let id { phone.defaults.set(id, forKey: "currentLogin") }
        return phone
    }

    @Test("R2: a first list that was cut off while it was written does not end the login of the update", arguments: ["", "{\"ids\":[\"cur"])
    func halfAList(text: String) async throws {
        let phone = updated(id: "one")
        phone.defaults.set(Data(text.utf8), forKey: ArchiveList.key)
        for _ in 0..<2 { #expect(await phone.launch().openName == "ana") }
        #expect(phone.vault.records[oldRecordName]?.cookie == "ana-saved")
    }

    @Test("R2: an update whose list is not written, and then an add that is cut off, leave the login usable", arguments: ["one", nil] as [String?])
    func updateNotWritten(id: String?) async throws {
        let phone = updated(id: id)
        phone.defaults.refuses = [ArchiveList.key]
        let store = await phone.launch()
        #expect(store.openName == "ana")
        let closed = try await phone.closedAtEachWrite { await #expect(throws: SessionError.notSaved) { try await store.add(work, username: "ben") } }
        #expect(closed.contains { $0.vault.records.count == 2 })
        for phone in closed {
            #expect(await phone.launch().openName == "ana")
            #expect(await phone.launch().names == ["ana"] && phone.vault.records.count == 1)
        }
    }

    @Test("R2: a login that was signed out after the update does not open when the list is gone", arguments: ["one", nil] as [String?])
    func signedOutAndNoList(id: String?) async throws {
        let phone = updated(id: id)
        let store = await phone.launch()
        phone.vault.refuse([.delete])
        await store.signOut()
        #expect(store.problem == nil && phone.vault.records.count == 1)
        phone.defaults.removeObject(forKey: ArchiveList.key)
        phone.vault.refuse([])
        let next = await phone.launch()
        #expect(next.phase == .archives && next.archives.allSatisfy { $0.needsSignIn(at: phone.now) })
        #expect(phone.vault.records.values.allSatisfy { $0.cookie == nil })
    }

    @Test("R8: a sign-out whose write nobody can check ends nothing, and nothing older is written over it", arguments: [true, false])
    func unsureSignOut(isOpen: Bool) async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben")], open: isOpen ? 0 : 1)
        let store = await phone.launch()
        let session = store.open
        phone.defaults.hides = [ArchiveList.key]
        await store.signOut("id-0")
        #expect(store.problem == .notSignedOut && store.open == session && store.names == ["ana", "ben"])
        #expect(phone.vault.records["id-0"]?.cookie == "ana-saved" && home.logouts.isEmpty)
        // Later writes, while it cannot be read and once it can.
        await store.open(isOpen ? "id-1" : "id-0")
        phone.defaults.hides = []
        #expect(phone.list?.ids == ["id-1"])
        try await store.add(work, username: "cleo")
        #expect(phone.list?.ids.first == "id-1" && phone.list?.ids.count == 2)
        #expect(await phone.launch().names == ["ben", "cleo"])
    }

    @Test("R1: what a later version adds to the list or to a record does not make them unreadable")
    func laterFields() async throws {
        func adding(to value: some Encodable) throws -> Data {
            var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
            fields["later"] = ["any": 1]
            return try JSONSerialization.data(withJSONObject: fields)
        }
        let phone = two(), list = try #require(phone.list), record = home.saved("ana", id: "id-0")
        phone.defaults.set(try adding(to: list), forKey: ArchiveList.key)
        #expect(ArchiveList.read(from: phone.defaults) == .list(list))
        #expect(try JSONDecoder().decode(StoredSession.self, from: adding(to: record)) == record)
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

    @Test("R5: a login that ended does not open when its record can be read only after the launch", arguments: [true, false])
    func endedAndReadLater(comesToFront: Bool) async throws {
        let phone = two()
        let store = await phone.launch()
        phone.vault.refuse([.save], for: "id-0")
        await store.sessionEnded()
        await store.open("id-1")
        let asked = home.mock.requests.count
        phone.vault.refuse([.save, .load], for: "id-0")
        let next = await phone.launch()
        phone.vault.refuse([.save], for: "id-0")
        if comesToFront {
            next.returnToFront()
            #expect(next.archives[0].needsSignIn(at: phone.now), "the row says nothing of it")
        }
        await next.open("id-0")
        #expect(next.openName == "ben" && next.adding == .signIn(home.address, prefilledToken: nil, reason: .ended, row: "id-0"))
        #expect(home.mock.requests.count == asked, "the dead login was sent")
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

    @Test("R9: Sign Out of All also ends the login of the old version whose update is still due", arguments: [true, false])
    func allWhileUpdateIsDue(canBeRead: Bool) async throws {
        let phone = updated(id: "one")
        phone.vault.refuse([.load], for: oldRecordName)
        let store = await phone.launch()
        try await store.connect(work.url)
        try await store.signIn(username: "ben", password: "right")
        try await store.add(work, username: "cleo")
        if canBeRead { phone.vault.refuse([], for: oldRecordName) }
        await store.signOutOfAll()
        #expect(home.sessions == (canBeRead ? [] : ["ana-saved"]))
        #expect(store.signOutUnconfirmed.count == (canBeRead ? 0 : 1) && store.signOutUnconfirmed.allSatisfy { !$0.name.isEmpty })
        phone.vault.refuse([], for: oldRecordName)
        let next = await phone.launch()
        #expect(next.phase == .connect && next.archives.isEmpty && phone.vault.records.isEmpty)
    }

    @Test("R9: Sign Out of All says nothing of an old login that was over before the update")
    func allWithAnOldLoginThatIsOver() async throws {
        let phone = updated(id: "one")
        phone.defaults.set("", forKey: "currentLogin")
        phone.vault.refuse([.load], for: oldRecordName)
        let store = await phone.launch()
        try await store.connect(work.url)
        try await store.signIn(username: "ben", password: "right")
        try await store.add(work, username: "cleo")
        await store.signOutOfAll()
        #expect(store.phase == .connect && store.signOutUnconfirmed.isEmpty)
    }

    @Test("R9: a Sign Out of All that shows only later in the settings clears the last address and name then")
    func allAfterUnsureWrite() async throws {
        let phone = two()
        let store = await phone.launch()
        #expect(store.lastServer != nil && store.lastUsername != nil)
        phone.defaults.hides = [ArchiveList.key]
        await store.signOutOfAll()
        #expect(store.problem == .notSignedOut && store.openName == "ana")
        phone.defaults.hides = []
        store.returnToFront()
        #expect(store.phase == .connect && store.archives.isEmpty)
        #expect(phone.defaults.string(forKey: "lastServer") == nil && phone.defaults.string(forKey: "lastUsername") == nil)
        #expect(phone.list?.isForgetDue == false)
        try await waitFor { home.sessions.isEmpty && work.sessions.isEmpty }
        #expect(phone.vault.records.isEmpty)
    }

    @Test("R9: Sign Out of All also ends the logins of a damaged list that could not be counted yet, or says that it could not",
          arguments: [true, false])
    func allWhileRebuildIsDue(canBeCounted: Bool) async throws {
        let phone = two()
        phone.defaults.set(Data("damaged".utf8), forKey: ArchiveList.key)
        phone.vault.refuse([.names])
        let store = await phone.launch()
        try await store.connect(work.url)
        try await store.signIn(username: "cleo", password: "right")
        if canBeCounted { phone.vault.refuse([]) }
        await store.signOutOfAll()
        #expect(work.sessions.contains("ben-saved") == !canBeCounted && home.sessions.isEmpty == canBeCounted)
        #expect(store.signOutUnconfirmed.isEmpty == canBeCounted && store.signOutUnconfirmed.allSatisfy { !$0.name.isEmpty })
        phone.vault.refuse([])
        let next = await phone.launch()
        #expect(next.phase == .connect && next.archives.isEmpty && phone.vault.records.isEmpty)
    }

    @Test("R3: after a write that nobody could check, an archive that the list no longer names does not open")
    func openAfterUnsureSignOut() async throws {
        let phone = two()
        let store = await phone.launch()
        phone.defaults.hides = [ArchiveList.key]
        await store.signOut("id-1")
        #expect(store.problem == .notSignedOut)
        phone.defaults.hides = []
        await store.open("id-1")
        #expect(store.openName == "ana" && store.names == ["ana"] && work.checks == 0)
        #expect(phone.list?.ids == ["id-0"] && phone.list?.open == "id-0")
        try await waitFor { work.sessions.isEmpty }
        #expect(phone.vault.records.keys.sorted() == ["id-0"] && home.logouts.isEmpty)
    }

    @Test("R8: a second try to sign out an archive that is out of the list by then ends its session, or says that it could not",
          arguments: [true, false])
    func secondSignOut(confirms: Bool) async throws {
        let phone = two()
        let store = await phone.launch()
        if !confirms { work.special { $0.path == "/api/logout" ? .transportFailure(.timedOut) : nil } }
        phone.defaults.hides = [ArchiveList.key]
        await store.signOut("id-1")
        phone.defaults.hides = []
        await store.signOut("id-1")
        try await waitFor { confirms ? work.sessions.isEmpty : store.signOutUnconfirmed.map(\.server) == [work.address] }
        #expect(store.openName == "ana" && store.names == ["ana"] && store.signOutUnconfirmed.isEmpty == confirms)
    }

    @Test("R9: after a write that nobody could check, Sign Out of All ends the add that did reach the list")
    func allAfterUnsureAdd() async throws {
        let phone = two()
        let store = await phone.launch()
        let new = ArchiveServer()
        store.startAdding()
        try await store.connect(new.url)
        phone.defaults.hides = [ArchiveList.key]
        await #expect(throws: SessionError.notSaved) { try await store.signIn(username: "cleo", password: "right") }
        phone.defaults.hides = []
        await store.signOutOfAll()
        #expect(new.sessions.isEmpty && store.phase == .connect)
        let next = await phone.launch()
        #expect(next.phase == .connect && next.archives.isEmpty && phone.vault.records.isEmpty)
    }

    @Test("R8: an open archive that the list no longer names closes once the list is read again")
    func openOneNotNamed() async throws {
        let phone = two()
        let store = await phone.launch()
        phone.defaults.hides = [ArchiveList.key]
        await store.signOut("id-0")
        #expect(store.openName == "ana" && store.problem == .notSignedOut)
        phone.defaults.hides = []
        store.returnToFront()
        #expect(store.phase == .archives && store.names == ["ben"])
        try await waitFor { home.sessions.isEmpty }
        #expect(phone.vault.records.keys.sorted() == ["id-1"])
    }

    @Test("R7: the same login again takes the place of a row that could not be read at the launch")
    func sameLoginReadLater() async throws {
        let phone = two()
        phone.vault.refuse([.load], for: "id-1")
        let store = await phone.launch()
        phone.vault.refuse([], for: "id-1")
        try await store.add(work, username: "ben")
        #expect(store.names == ["ana", "ben"] && phone.vault.records.count == 2)
        try await waitFor { work.sessions == ["ben#1"] }
    }

    @Test("R16: a login answer that cannot be read still has its session ended")
    func brokenLoginAnswer() async throws {
        let store = await two().launch()
        let new = ArchiveServer()
        new.special { request in
            request.path == "/api/login" ? .json("<html>", headers: ["Set-Cookie": "viewer_auth=late; Path=/"]) : nil
        }
        await #expect(throws: SessionError.self) { try await store.add(new, username: "cleo") }
        #expect(new.logouts == ["viewer_auth=late"] && store.openName == "ana" && store.archives.count == 2)
    }

    @Test("R8: an open archive whose record cannot be read is signed out on its server all the same", arguments: [true, false])
    func signOutOpenUnreadable(ofAll: Bool) async throws {
        let phone = two()
        let store = await phone.launch()
        phone.vault.refuse([.load], for: "id-0")
        if ofAll { await store.signOutOfAll() } else { await store.signOut() }
        #expect(home.sessions.isEmpty && store.signOutUnconfirmed.isEmpty)
    }

    @Test("R8: a login that cannot be read gets no logout, and the notice says so with what its row said",
          arguments: [true, false], [true, false])
    func signOutUnreadable(ofAll: Bool, wasRead: Bool) async throws {
        let phone = two()
        if !wasRead { phone.vault.refuse([.load], for: "id-1") }
        let store = await phone.launch()
        phone.vault.refuse([.load], for: "id-1")
        let name = try #require(ArchiveText.all(store.archives)["id-1"]).name
        if ofAll { await store.signOutOfAll() } else { await store.signOut("id-1") }
        #expect(store.signOutUnconfirmed.map(\.name) == [name] && work.logouts.isEmpty)
        #expect(store.signOutNotice?.contains(name) == true)
    }

    @Test("R8: an ended login and an open server that cannot be read have no session left to speak of")
    func signOutNothingLeft() async throws {
        let open = ArchiveServer(isOpen: true)
        let phone = Phone([home.saved("ana"), work.saved("ben", expires: .distantPast), open.saved("", role: .anonymous)])
        let store = await phone.launch()
        phone.vault.refuse([.load])
        await store.signOutOfAll()
        #expect(store.signOutUnconfirmed.isEmpty && home.sessions.isEmpty)
    }

    @Test("R10: a list with one name twice, or with an open one that it does not name, counts as damaged",
          arguments: [(["id-0", "id-0", "id-1"], nil), (["id-0", "id-1"], "id-7")] as [([String], String?)])
    func impossibleList(ids: [String], open: String?) async throws {
        let phone = two()
        var list = ArchiveList()
        (list.ids, list.open) = (ids, open)
        phone.defaults.set(try JSONEncoder().encode(list), forKey: ArchiveList.key)
        #expect(ArchiveList.read(from: phone.defaults) == .unreadable)
        let store = await phone.launch()
        #expect(store.phase == .archives && store.archives.map(\.id).sorted() == ["id-0", "id-1"])
        #expect(store.archives.allSatisfy { $0.needsSignIn(at: phone.now) })
    }

    @Test("R10: no list makes the words of the rows crash")
    func repeatedRow() {
        let archive = SavedArchive(id: "id-0", record: home.saved("ana"))
        #expect(ArchiveText.all([archive, archive]).count == 1)
    }

    @Test("R10: a list that this install wrote and that is gone counts as damaged, also when it held only the login of the update",
          arguments: [true, false], [true, false])
    func missingList(canBeCounted: Bool, hasAnother: Bool) async throws {
        let phone = updated(id: "one")
        let store = await phone.launch()
        if hasAnother { try await store.add(work, username: "ben") }
        let asked = home.mock.requests.count
        phone.defaults.removeObject(forKey: ArchiveList.key)
        if !canBeCounted {
            phone.vault.refuse([.names, .load])
            #expect(await phone.launch().open == nil)
            phone.vault.refuse([])
        }
        for _ in 0..<2 {
            let next = await phone.launch()
            #expect(next.phase == .archives && Set(next.names) == (hasAnother ? ["ana", "ben"] : ["ana"]))
            #expect(next.archives.allSatisfy { $0.needsSignIn(at: phone.now) } && phone.vault.records.values.allSatisfy { $0.cookie == nil })
            #expect(next.lastServer == nil)
        }
        #expect(home.mock.requests.count == asked)
    }

    @Test("R10: a list that is gone while the update is still due counts as damaged too, so what was added since stays")
    func missingListWhileUpdateIsDue() async throws {
        let phone = updated(id: "one")
        phone.vault.refuse([.load], for: oldRecordName)
        let store = await phone.launch()
        try await store.connect(work.url)
        try await store.signIn(username: "ben", password: "right")
        phone.defaults.removeObject(forKey: ArchiveList.key)
        phone.vault.refuse([], for: oldRecordName)
        for _ in 0..<2 {
            let next = await phone.launch()
            #expect(next.phase == .archives && Set(next.names) == ["ana", "ben"])
            #expect(next.archives.allSatisfy { $0.needsSignIn(at: phone.now) })
        }
    }

    @Test("R3: files of one archive that cannot be deleted are never given out for another, and go as soon as they can")
    func filesThatStay() async throws {
        let phone = two()
        for (server, text) in [(home, "ana's"), (work, "ben's")] {
            server.special { $0.path.hasPrefix("/media/") ? .init(body: Data(text.utf8)) : nil }
        }
        let store = await phone.launch()
        func file(_ key: String) async throws -> URL {
            try await store.files.download(ref: "chat", key: key, fileName: "photo.jpg", client: try #require(store.open).client)
        }
        let first = try await file("1")
        let lock = { (isOn: Bool) in try FileManager.default.setAttributes([.immutable: isOn], ofItemAtPath: first.path(percentEncoded: false)) }
        try lock(true)
        defer { try? lock(false) }
        await store.open("id-1")
        #expect(store.openName == "ben" && FileManager.default.fileExists(atPath: first.path(percentEncoded: false)))
        // The same message: an error, and not the file of the other one. Any other one works.
        await #expect(throws: MediaFailure.self) { try await file("1") }
        #expect(try String(contentsOf: await file("2"), encoding: .utf8) == "ben's")
        #expect(phone.list?.isCleanupDue == true)
        try lock(false)
        await store.open("id-0")
        #expect(!FileManager.default.fileExists(atPath: first.path(percentEncoded: false)) && phone.list?.isCleanupDue == false)
    }

    @Test("R3: the shared cache is emptied only when nothing of the old archive runs any more")
    func cacheAfterTheRequests() async throws {
        final class WatchedCache: URLCache, @unchecked Sendable {
            var before: (() -> Void)?
            override func removeAllCachedResponses() { before?(); super.removeAllCachedResponses() }
        }
        let phone = two(), cache = WatchedCache(memoryCapacity: 1024 * 1024, diskCapacity: 0, directory: nil)
        home.special { request in
            guard request.path == "/api/stats" else { return nil }
            var answer = MockServer.Response.json("{}")
            answer.gate = MockServer.Gate()
            return answer
        }
        let store = SessionStore(vault: phone.vault, defaults: phone.defaults, configuration: MockServer.configuration(), cache: cache,
                                 files: phone.files)
        await store.restore()
        let client = try #require(store.open).client
        let request = Task { try? await client.data(for: .stats) }
        try await waitFor { home.mock.requests(to: "/api/stats").count == 1 }
        var running: [Int] = []
        cache.before = {
            let count = Mutex(-1), done = DispatchSemaphore(value: 0)
            client.urlSession.getAllTasks { tasks in count.withLock { $0 = tasks.count }; done.signal() }
            done.wait()
            running.append(count.withLock { $0 })
        }
        await store.open("id-1")
        #expect(running == [0] && client.hasEnded && store.openName == "ben")
        _ = await request.value
    }

    // MARK: - Servers and clocks

    @Test("R15: the first session of an open server has the server's word about downloads too, and silence keeps them off",
          arguments: ["true", "false", nil] as [String?], [true, false])
    func openServerPolicy(noDownload: String?, throughLogin: Bool) async throws {
        let open = ArchiveServer(isOpen: true), asked = Mutex(0)
        let policy = noDownload.map { #", "no_download": \#($0)"# } ?? ""
        open.special { request in
            if request.path == "/api/login" { return .json(#"{"success": true, "message": "No login is needed"}"#) }
            let isFirst = asked.withLock { $0 += 1; return $0 == 1 }
            return isFirst && throughLogin ? .json(#"{"authenticated": false, "auth_required": true}"#)
                : .json(#"{"authenticated": true, "auth_required": false\#(policy)}"#)
        }
        let store = await two().launch()
        store.startAdding()
        try await store.connect(open.url)
        if throughLogin { try await store.signIn(username: "ana", password: "right") }
        #expect(store.open?.stored.role == .anonymous && store.open?.noDownload == (noDownload != "false"))
    }

    @Test("R5: an open server that begins to ask for a login stays \"Sign in again\", until it is open again or someone signs in",
          arguments: [true, false])
    func openServerCloses(opensAgain: Bool) async throws {
        let open = ArchiveServer(isOpen: true)
        let phone = Phone([open.saved("", role: .anonymous), work.saved("ben")])
        open.special { $0.path == "/api/auth/check" && $0.cookie == nil ? .json(#"{"authenticated": false, "auth_required": true}"#) : nil }
        for _ in 0..<2 {
            let store = await phone.launch()
            #expect(store.phase == .signIn(open.address, prefilledToken: nil, reason: .ended))
            #expect(store.archives.map { $0.needsSignIn(at: phone.now) } == [true, false])
        }
        let store = await phone.launch()
        if opensAgain {
            open.special(nil)
            await store.open("id-1")
            await store.open("id-0")
            try await waitFor { store.openArchive == "id-0" }
            #expect(store.adding == nil && store.open?.noDownload == false)
            #expect(await phone.launch().openArchive == "id-0")
        } else {
            open.special { request in
                switch request.path {
                case "/api/login": .json(#"{"success": true}"#, headers: ["Set-Cookie": "viewer_auth=new; Path=/"])
                case "/api/auth/check" where request.cookie != nil:
                    .json(#"{"authenticated": true, "auth_required": true, "username": "ana", "role": "viewer"}"#)
                default: .json(#"{"authenticated": false, "auth_required": true}"#)
                }
            }
            try await store.signIn(username: "ana", password: "right")
        }
        #expect(store.archives.count == 2 && store.archives.allSatisfy { !$0.needsSignIn(at: phone.now) })
    }

    /// A phone whose open archive is of a server that began to ask for a login, and the server that will answer the next check so.
    private func closedServer(then answer: MockServer.Response) async throws -> (phone: Phone, server: ArchiveServer) {
        let open = ArchiveServer(isOpen: true), phone = Phone([open.saved("", role: .anonymous)])
        open.special { $0.path == "/api/auth/check" ? .json(#"{"authenticated": false, "auth_required": true}"#) : nil }
        #expect(await phone.launch().signInArchive?.id == "id-0")
        open.special { $0.path == "/api/auth/check" ? answer : nil }
        return (phone, open)
    }

    @Test("R5: an open server that answers once the user went on to another address opens nothing over the form", arguments: [true, false])
    func openServerAnswersLate(goesOn: Bool) async throws {
        let gate = MockServer.Gate()
        var answer = MockServer.Response.json(#"{"authenticated": true, "auth_required": false}"#)
        answer.gate = gate
        let (phone, open) = try await closedServer(then: answer)
        let store = phone.store(), asked = open.checks
        let screen = try HostedScreen(RootView(store: store))
        try await waitFor { open.checks == asked + 1 }
        let change = String(localized: "signin.changeServer")
        #expect(await screen.wait { $0.element(change) != nil })
        if goesOn {
            #expect(screen.element(change)?.accessibilityActivate() == true)
            #expect(await screen.wait { $0.element(change) == nil })
        }
        gate.open()
        if goesOn {
            try await Task.sleep(for: .milliseconds(500))
            #expect(store.openArchive == nil && store.signInArchive?.id == "id-0")
        } else {
            try await waitFor { store.openArchive == "id-0" }
        }
    }

    @Test("R5: an open server is not asked again when the user went on to another address while the launch still clears")
    func otherServerDuringTheLaunch() async throws {
        let (phone, open) = try await closedServer(then: .json(#"{"authenticated": true, "auth_required": false}"#))
        let store = phone.store(), asked = open.checks, gate = MockServer.Gate()
        store.addWipeStep { while !gate.isOpen { try? await Task.sleep(for: .milliseconds(5)) } }
        let launch = Task { await store.restore() }
        try await waitFor { store.signInArchive?.id == "id-0" }
        store.changeServer()
        gate.open()
        await launch.value
        try await Task.sleep(for: .milliseconds(300))
        #expect(store.openArchive == nil && store.signInArchive?.id == "id-0" && open.checks == asked)
    }

    @Test("R3: a pause that an open server asks for behind the sign-in screen holds for the next look at it")
    func pauseBehindTheSignIn() async throws {
        let (phone, open) = try await closedServer(then: .json("{}", status: 503, headers: ["Retry-After": "60"]))
        let store = phone.store(), asked = open.checks
        await store.restore()
        try await waitFor { open.checks == asked + 1 }
        try await Task.sleep(for: .milliseconds(300))
        await #expect(throws: SessionError.self) { try await store.connect(open.url) }
        #expect(open.checks == asked + 1, "it was asked again in its pause")
    }

    @Test("R15: when the check after a login without a cookie fails, it is asked again and downloads come back", arguments: [true, false])
    func policyAfterAnonymousLogin(fails: Bool) async throws {
        let new = ArchiveServer(), checks = Mutex(0)
        new.special { request in
            if request.path == "/api/login" { return .json(#"{"success": true, "message": "No login is needed"}"#) }
            switch checks.withLock({ $0 += 1; return $0 }) {
            case 1: return .json(#"{"authenticated": false, "auth_required": true}"#)
            case 2 where fails: return .transportFailure(.timedOut)
            case 2: return .json(#"{"authenticated": true, "auth_required": false}"#)
            default: return .json(#"{"authenticated": true, "auth_required": false, "no_download": false}"#)
            }
        }
        let store = await two().launch()
        try await store.add(new, username: "cleo")
        if fails {
            try await waitFor { store.open?.noDownload == false }
        } else {
            // An answer that says nothing about downloads is an answer.
            try await Task.sleep(for: .milliseconds(300))
            #expect(store.open?.noDownload == true && new.checks == 2)
        }
    }

    @Test("R3: a pause that a server asks for after a login without a cookie holds for the next look at it")
    func pauseAfterAnonymousLogin() async throws {
        let new = ArchiveServer(), checks = Mutex(0)
        new.special { request in
            if request.path == "/api/login" { return .json(#"{"success": true, "message": "No login is needed"}"#) }
            let isFirst = checks.withLock { $0 += 1; return $0 == 1 }
            return isFirst ? .json(#"{"authenticated": false, "auth_required": true}"#)
                : .json("{}", status: 503, headers: ["Retry-After": "60"])
        }
        let store = await two().launch()
        try await store.add(new, username: "cleo")
        #expect(store.open?.stored.role == .anonymous && store.open?.noDownload == true && new.checks == 2)
        await #expect(throws: SessionError.self) { try await store.connect(new.url) }
        #expect(new.checks == 2, "it was asked again in its pause")
    }

    @Test("R8: the sign-in screen of an ended archive also names one that did not confirm its sign-out from there")
    func noticeOnTheSignIn() async throws {
        work.special { $0.path == "/api/logout" ? .transportFailure(.timedOut) : nil }
        let store = Phone([home.saved("ana", expires: .distantPast), work.saved("ben")]).store()
        let screen = try HostedScreen(RootView(store: store))
        let reason = String(localized: "signin.notice.expired")
        #expect(await screen.wait { $0.element { $0.contains(reason) } != nil })
        await store.signOut("id-1")
        let notice = try #require(store.signOutNotice)
        #expect(await screen.wait { $0.element { $0.contains(notice) } != nil })
        #expect(screen.element { $0.contains(reason) } != nil)
    }

    @Test("R9: the sign-in screen of a server that did not confirm its sign-out still names the other one that did not")
    func noticeOfTheOther() async throws {
        for server in [home, work] { server.special { $0.path == "/api/logout" ? .transportFailure(.timedOut) : nil } }
        let store = two().store()
        let screen = try HostedScreen(RootView(store: store))
        try await waitFor { store.openName == "ana" }
        await store.signOutOfAll()
        try await store.connect(home.url)
        let notice = try #require(store.signOutNotice), change = String(localized: "signin.changeServer")
        #expect(await screen.wait { $0.element(change) != nil })
        #expect(await screen.wait { $0.element { $0.contains(notice) } != nil })
        #expect(notice.contains(work.mock.host) && screen.element { $0.contains(String(localized: "signin.notice.localSignOut")) } == nil)
    }

    @Test("R5: a tap on the open archive whose cookie has expired leads to its sign-in")
    func openOneExpired() async throws {
        let phone = Phone([home.saved("ana", expires: Date().addingTimeInterval(86_400)), work.saved("ben")])
        let ahead = Mutex(0.0)
        let store = SessionStore(vault: phone.vault, defaults: phone.defaults, configuration: MockServer.configuration(),
                                 cache: phone.cache, files: phone.files,
                                 now: { Date().addingTimeInterval(ahead.withLock { $0 }) })
        await store.restore()
        await store.open("id-0")
        #expect(store.openName == "ana")
        try phone.leaveAFile()
        ahead.withLock { $0 = 172_800 }
        await store.open("id-0")
        #expect(store.phase == .signIn(home.address, prefilledToken: nil, reason: .expired) && store.phaseArchive?.id == "id-0")
        #expect(phone.vault.records["id-0"]?.cookie == nil && !phone.hasFiles && home.logouts.isEmpty && home.checks == 1)
    }

    @Test("R3: a server that asked for a pause is not asked again by a switch away and back")
    func pauseAcrossSwitches() async throws {
        let phone = two()
        home.special { $0.path == "/api/auth/check" ? .json("{}", status: 503, headers: ["Retry-After": "60"]) : nil }
        let store = await phone.launch()
        #expect(home.checks == 1)
        await store.open("id-1")
        await store.open("id-0")
        #expect(home.checks == 1 && store.openName == "ana" && store.open?.noDownload == true && store.connectionProblem != nil)
    }

    @Test("R3: a pause that a server asked for on any route outlives a switch away and back, holds no other archive, and ends")
    func routePauseAcrossSwitches() async throws {
        let phone = two()
        home.special { $0.path == "/api/stats" ? .json("{}", status: 503, headers: ["Retry-After": "3"]) : nil }
        let store = await phone.launch()
        func ask() async -> APIError? {
            do { _ = try await store.open?.client.data(for: .stats); return nil } catch { return error as? APIError }
        }
        #expect(await ask()?.retryAt != nil)
        home.special(nil)
        await store.open("id-1")
        #expect(await ask() == nil && work.mock.requests(to: "/api/stats").count == 1)
        await store.open("id-0")
        #expect(await ask()?.retryAt != nil && home.mock.requests(to: "/api/stats").count == 1, "it was asked again in its pause")
        try await Task.sleep(for: .seconds(3.2))
        #expect(await ask() == nil && home.mock.requests(to: "/api/stats").count == 2, "the pause does not end")
    }

    @Test("R6: the account name of one server is not offered to a saved archive of another")
    func nameOfAnother() async throws {
        let phone = Phone([home.saved("ana"), work.saved("token:Hike", role: .token, expires: .distantPast, token: "Hike-1")])
        // The first one is open, so its name is the last one, and it stays saved.
        let store = await phone.launch()
        await store.open("id-1")
        #expect(store.adding == .signIn(work.address, prefilledToken: nil, reason: .expired, row: "id-1"))
        #expect(store.lastUsername(on: work.address) == nil && store.lastUsername(on: home.address) == "ana")
    }

    @Test("R6: nothing can be typed or pasted into the form while a sign-in runs, and Cancel works", arguments: ["Hike-1", nil] as [String?])
    func formWhileSigningIn(token: String?) async throws {
        let store = await two().launch()
        let new = ArchiveServer(), gate = MockServer.Gate()
        new.special { request in
            guard request.method == "POST", request.path != "/api/logout" else { return nil }
            var answer = MockServer.Response.json("{}", status: 401)
            answer.gate = gate
            return answer
        }
        store.startAdding()
        try await store.connect(new.url)
        let screen = try HostedScreen(SignInView(server: new.address, prefilledToken: token, reason: nil, username: "ana",
                                                 onCancel: { store.cancelAdding() }, onChangeServer: {}).environment(store))
        /// Every field and the choice between account and link. SwiftUI only keeps the taps from a field of several lines.
        func isOff() -> [Bool] {
            screen.views(UITextField.self).map { !$0.isEnabled } + screen.views(UITextView.self).map { !screen.takesTaps($0) }
                + screen.views(UISegmentedControl.self).map { !$0.isEnabled || !$0.isUserInteractionEnabled }
        }
        #expect(await screen.wait { _ in isOff().count == (token == nil ? 3 : 2) && !isOff().contains(true) }, "\(isOff())")
        let form = SessionStore.SignInForm(server: new.address, row: nil)
        let attempt = Task {
            if let token { try await store.signIn(token: token, from: form) } else { try await store.signIn(username: "ana", password: "x", from: form) }
        }
        #expect(await screen.wait { _ in store.isSigningIn && !isOff().contains(false) }, "\(isOff())")
        #expect(screen.element(String(localized: "common.cancel"))?.accessibilityTraits.contains(.notEnabled) == false)
        store.cancelAdding()
        gate.open()
        await #expect(throws: SessionError.self) { try await attempt.value }
    }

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

    @Test("R5: the rows follow the clock of the device, also when it is set to a later or an earlier time")
    func clockIsSet() async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben", expires: Date().addingTimeInterval(86_400))], open: nil)
        let ahead = Mutex(0.0)
        let store = SessionStore(vault: phone.vault, defaults: phone.defaults, configuration: MockServer.configuration(),
                                 cache: phone.cache, files: phone.files,
                                 now: { Date().addingTimeInterval(ahead.withLock { $0 }) })
        await store.restore()
        let screen = try HostedScreen(ArchivesView().environment(store))
        let host = work.mock.host, state = String(localized: "archives.state.signInAgain")
        func isMarked(_ screen: HostedScreen) -> Bool { screen.element { $0.contains(host) }?.accessibilityValue == state }
        #expect(await screen.wait { $0.element { $0.contains(host) } != nil })
        #expect(!isMarked(screen))
        for (seconds, marked) in [(172_800.0, true), (0, false)] {
            ahead.withLock { $0 = seconds }
            NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
            #expect(await screen.wait { isMarked($0) == marked })
        }
        // A list that opens later reads the clock again, without a word from the system.
        ahead.withLock { $0 = 172_800 }
        #expect(await (try HostedScreen(ArchivesView().environment(store))).wait(until: isMarked))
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
        #expect(["id-0", "id-2"].allSatisfy { notice.contains(rows[$0]!.lines.joined(separator: " · ")) })
        #expect(notice.contains("ben"), "the notice of the sign-out before it is gone")
    }

    @Test("R9: Sign Out of All keeps the notice of a sign-out that still runs")
    func allDuringASignOut() async throws {
        let gate = MockServer.Gate()
        work.special { request in
            guard request.path == "/api/logout" else { return nil }
            var answer = MockServer.Response.json("{}", status: 500)
            answer.gate = gate
            return answer
        }
        let store = await Phone([home.saved("ana"), work.saved("ben"), home.saved("cleo")], open: 1).launch()
        let one = Task { await store.signOut() }
        try await waitFor { work.logouts.count == 1 }
        let all = Task { await store.signOutOfAll() }
        try await waitFor { store.phase == .connect }
        gate.open()
        await one.value
        await all.value
        #expect(store.signOutUnconfirmed.map(\.server) == [work.address] && home.sessions.isEmpty)
    }

    @Test("R13: a demo that is overtaken by an archive opens nothing over it and says nothing")
    func overtakenDemo() async throws {
        let phone = Phone([home.saved("ana"), work.saved("ben")], open: nil)
        let store = await phone.launch()
        let gate = MockServer.Gate()
        store.addWipeStep { while !gate.isOpen { try? await Task.sleep(for: .milliseconds(5)) } }
        let demo = Task { try await store.startDemo() }
        await Task.yield()
        let change = Task { await store.open("id-1") }
        try await waitFor { store.phase == .restoring }
        gate.open()
        await #expect(throws: SessionError.api(.transport(.cancelled))) { try await demo.value }
        await change.value
        #expect(store.openName == "ben" && store.problem == nil && store.connectionProblem == nil && phone.list?.open == "id-1")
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
