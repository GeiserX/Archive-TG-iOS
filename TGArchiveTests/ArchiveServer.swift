import Foundation
import Synchronization
@testable import TGArchive

/// An archive server that knows its sessions: a login makes one, a logout ends it, and the check says whose it is.
final class ArchiveServer: Sendable {
    private struct State {
        struct Special { let answer: @Sendable (MockServer.Recorded) -> MockServer.Response? }
        var sessions: [String: (name: String, role: String)] = [:]
        var made = 0
        var noDownload: Set<String> = []
        var special: Special?
    }

    private final class Box: Sendable { let state = Mutex(State()) }
    private let box = Box()
    let mock: MockServer

    /// `isOpen` has no login at all. A share link's token is its label with something after a dash.
    init(isOpen: Bool = false, noDownload: Set<String> = []) {
        let box = box
        box.state.withLock { $0.noDownload = noDownload }
        mock = MockServer { request in
            if let special = box.state.withLock({ $0.special }), let answer = special.answer(request) { return answer }
            let cookie = request.cookie.map { String($0.dropFirst("viewer_auth=".count)) } ?? ""
            let session = box.state.withLock { $0.sessions[cookie] }
            func login(_ name: String, role: String) -> MockServer.Response {
                let cookie = box.state.withLock { state in
                    state.made += 1
                    state.sessions["\(name)#\(state.made)"] = (name, role)
                    return "\(name)#\(state.made)"
                }
                return .json(#"{"success": true, "role": "\#(role)", "username": "\#(name)"}"#,
                             headers: ["Set-Cookie": "viewer_auth=\(cookie); HttpOnly; Path=/"])
            }
            let sent = request.body.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
            switch (request.method, request.path) {
            case ("GET", "/api/auth/check"):
                if isOpen { return .json(#"{"authenticated": true, "auth_required": false, "no_download": false}"#) }
                guard let session else { return .json(#"{"authenticated": false, "auth_required": true}"#) }
                let off = box.state.withLock { $0.noDownload.contains(session.name) }
                return .json(#"{"authenticated": true, "auth_required": true, "role": "\#(session.role)", "#
                    + #""username": "\#(session.name)", "no_download": \#(off)}"#)
            case ("POST", "/api/login"):
                guard sent["password"] == "right" else { return .json("{}", status: 401) }
                return login(sent["username"] ?? "", role: "viewer")
            case ("POST", "/auth/token"):
                let token = sent["token"] ?? ""
                guard let end = token.lastIndex(of: "-") else { return .json("{}", status: 401) }
                return login("token:" + token[..<end], role: "token")
            case ("POST", "/api/logout"):
                box.state.withLock { $0.sessions[cookie] = nil }
                return .json(#"{"success": true}"#)
            default:
                return session == nil && !isOpen ? .json("{}", status: 401) : .json("{}")
            }
        }
    }

    var address: ServerAddress { mock.address }
    var url: String { mock.address.baseURL.absoluteString }
    /// The cookies of the sessions that still last.
    var sessions: [String] { box.state.withLock { $0.sessions.keys.sorted() } }
    var logouts: [String] { mock.requests(to: "/api/logout").compactMap(\.cookie) }
    var checks: Int { mock.requests(to: "/api/auth/check").count }

    /// Answers some requests in another way; nil goes on as usual.
    func special(_ answer: (@Sendable (MockServer.Recorded) -> MockServer.Response?)?) {
        box.state.withLock { $0.special = answer.map { .init(answer: $0) } }
    }

    func setNoDownload(_ names: Set<String>) { box.state.withLock { $0.noDownload = names } }
    /// As when the server's owner ends it.
    func end(_ cookie: String) { box.state.withLock { $0.sessions[cookie] = nil } }

    /// A login that an earlier run saved.
    func saved(_ name: String, role: StoredSession.Role = .viewer, expires: Date? = nil, noDownload: Bool = false,
               token: String? = nil, id: String? = nil) -> StoredSession {
        let cookie = "\(name)-saved"
        if role != .anonymous { box.state.withLock { $0.sessions[cookie] = (name, role.rawValue) } }
        return StoredSession(server: address, cookie: role == .anonymous ? nil : cookie, cookieExpires: expires,
                             username: role == .anonymous ? nil : name, role: role, noDownload: noDownload, id: id,
                             linkFingerprint: token.map(StoredSession.fingerprint))
    }
}

/// App settings in memory that tell a test of each write, and can refuse one. Hundreds of real ones, one for each moment of
/// a test, are more than the simulator's settings service takes: it then refuses the writes of every app.
final class WatchedDefaults: UserDefaults, @unchecked Sendable {
    private(set) var values: [String: Any] = [:]
    var onChange: (() -> Void)?
    var refuses: Set<String> = []
    /// Not given back, though a write of it lands.
    var hides: Set<String> = []

    init(_ values: [String: Any] = ["installMarker": true]) {
        self.values = values
        super.init(suiteName: nil)!
    }

    override func object(forKey key: String) -> Any? { hides.contains(key) ? nil : values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    override func set(_ value: Bool, forKey key: String) { set(value as Any, forKey: key) }

    override func set(_ value: Any?, forKey key: String) {
        if refuses.contains(key) { return }
        values[key] = value
        onChange?()
    }

    override func removeObject(forKey key: String) {
        values[key] = nil
        onChange?()
    }
}

/// One phone: what outlives the app on it. Each launch gets a new store.
@MainActor
final class Phone {
    let vault: MemoryVault
    let defaults: WatchedDefaults
    let files = FakeArchive.files()
    let cache = MockServer.cache()
    let now = Date()

    init(_ vault: MemoryVault = MemoryVault(), defaults: WatchedDefaults = WatchedDefaults()) {
        self.vault = vault
        self.defaults = defaults
    }

    /// Starts with these logins saved under made-up ids, and the first of them open unless `open` says otherwise.
    convenience init(_ logins: [StoredSession], open: Int? = 0) {
        var list = ArchiveList(), records: [String: StoredSession] = [:]
        for (place, login) in logins.enumerated() {
            var login = login
            login.id = "id-\(place)"
            login.added = Date(timeIntervalSince1970: 1_790_000_000 + Double(place))
            records["id-\(place)"] = login
            list.ids.append("id-\(place)")
        }
        list.open = open.map { "id-\($0)" }
        self.init(MemoryVault(records: records))
        list.write(to: defaults)
    }

    func store() -> SessionStore {
        let now = now
        return SessionStore(vault: vault, defaults: defaults, configuration: MockServer.configuration(), cache: cache, files: files,
                     recheck: .milliseconds(50), now: { now })
    }

    func launch() async -> SessionStore {
        let store = store()
        await store.restore()
        return store
    }

    var list: ArchiveList? { if case let .list(list) = ArchiveList.read(from: defaults) { list } else { nil } }

    /// A downloaded file of whatever is open.
    @discardableResult
    func leaveAFile() throws -> URL {
        let file = files.root.appending(path: "chat/1/photo.jpg")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        return file
    }

    var hasFiles: Bool { FileManager.default.fileExists(atPath: files.root.path(percentEncoded: false)) }

    // MARK: - An app that is closed at any moment

    private struct Moment {
        let records: [String: StoredSession]
        let settings: [String: Any]
        let hasFiles: Bool
    }

    private var moments: [Moment] = []

    private func note() {
        moments.append(Moment(records: vault.records, settings: defaults.values, hasFiles: hasFiles))
    }

    /// Runs `work`, and gives a phone for each moment in it at which something was written: the same phone, had the app been
    /// closed right there. The first is the one before the work.
    func closedAtEachWrite(during work: () async throws -> Void) async throws -> [Phone] {
        moments = []
        note()
        vault.onChange { [weak self] in MainActor.assumeIsolated { self?.note() } }
        defaults.onChange = { [weak self] in MainActor.assumeIsolated { self?.note() } }
        try await work()
        vault.onChange(nil)
        defaults.onChange = nil
        return try moments.map { moment in
            let phone = Phone(MemoryVault(records: moment.records), defaults: WatchedDefaults(moment.settings))
            if moment.hasFiles { try phone.leaveAFile() }
            return phone
        }
    }
}

extension SessionStore {
    /// The session of the open archive.
    var open: Session? { if case let .ready(session) = phase { session } else { nil } }
    /// Who is open, as the server named them.
    var openName: String? { open?.stored.username }
    var names: [String?] { archives.map { $0.login?.username } }
    func id(of name: String) -> String? { archives.first { $0.login?.username == name }?.id }

    /// "Add Archive" from the button to the end.
    func add(_ server: ArchiveServer, username: String) async throws {
        startAdding()
        try await connect(server.url)
        try await signIn(username: username, password: "right")
    }

    func add(_ server: ArchiveServer, token: String) async throws {
        startAdding()
        try await connect(server.url)
        try await signIn(token: token)
    }
}
