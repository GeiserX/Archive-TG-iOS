import CryptoKit
import Foundation

/// One saved login, as kept in the Keychain. The password and the share token are never part of it, so the app cannot
/// sign in again on its own.
struct StoredSession: Codable, Hashable, Sendable {
    enum Role: String, Codable, Hashable, Sendable {
        case master, viewer, token, anonymous

        /// The role `/api/auth/check` names; anything unknown is treated as a plain viewer.
        init(serverRole: String?) {
            self = serverRole.flatMap(Role.init(rawValue:)) ?? .viewer
        }
    }

    let server: ServerAddress
    /// The `viewer_auth` value; nil for an anonymous server, and for a login whose session is over.
    var cookie: String?
    let cookieExpires: Date?
    let username: String?
    let role: Role
    var noDownload: Bool
    /// The name of its record. Made here at the sign-in, and says nothing about the login. None in one that an older
    /// version stored.
    var id: String?
    /// When it was added here. None in one from a version that kept a single login.
    var added: Date?
    /// Which share link it came from. The token itself is never stored, and nobody can sign in with this.
    var linkFingerprint: String?

    func isExpired(at now: Date) -> Bool {
        guard let cookieExpires else { return false }
        return cookieExpires <= now
    }

    /// The account name the server gave.
    var accountName: String? {
        switch role {
        case .master, .viewer: username.flatMap { $0.isEmpty ? nil : $0 }
        case .token, .anonymous: nil
        }
    }

    /// Whether someone can have typed `name` for this login: the server can write it in another case, or not say it.
    func canBe(_ name: String) -> Bool {
        guard role == .master || role == .viewer else { return false }
        return accountName.map { $0.caseInsensitiveCompare(name) == .orderedSame } ?? true
    }

    /// The label the owner gave a share link, from the `token:<label>` username the server reports.
    var linkLabel: String? {
        guard role == .token, var name = username else { return nil }
        if name.hasPrefix("token:") { name.removeFirst("token:".count) }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// The same login again: the address, and the name the server gave, or the share link itself, whose label says
    /// nothing. A name or a link that is not known is equal to nothing.
    func isSameLogin(as other: StoredSession) -> Bool {
        guard server == other.server else { return false }
        switch (role, other.role) {
        case (.anonymous, .anonymous): return true
        case (.token, .token): return linkFingerprint != nil && linkFingerprint == other.linkFingerprint
        default: return accountName != nil && accountName == other.accountName
        }
    }

    static func fingerprint(ofToken token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// A saved login for the screens, without its cookie.
struct SavedArchive: Identifiable, Hashable, Sendable {
    let id: String
    /// Nil while the Keychain does not let the app read it. The row stays, so that nothing looks lost.
    let login: StoredSession?
    private let hasCookie: Bool
    /// The list says that its session is over.
    var hasEnded = false

    init(id: String, record: StoredSession?) {
        self.id = id
        hasCookie = record?.cookie != nil
        var login = record
        login?.cookie = nil
        self.login = login
    }

    var isOpenServer: Bool { login?.role == .anonymous }

    /// Its session is over: ended by the server, or past its date.
    func needsSignIn(at now: Date) -> Bool {
        guard let login else { return false }
        return hasEnded || login.role != .anonymous && (!hasCookie || login.isExpired(at: now))
    }

    func endReason(at now: Date) -> EndReason { login?.isExpired(at: now) == true ? .expired : .ended }
}

/// What stands outside the Keychain: the made-up ids of the logins, their order and what is still due. It is the truth: a
/// record that it does not name is a login that is over or an attempt that was given up, and the next launch deletes it. Every change is one
/// write, so an app that is closed at any moment finds the state before it or after it.
struct ArchiveList: Codable, Equatable, Sendable {
    static let key = "archives"

    /// In the order they were added.
    var ids: [String] = []
    /// The one a launch opens, or none.
    var open: String?
    /// Logins whose session is over while the record may still hold its cookie, and open servers that now ask for a login.
    var dead: [String] = []
    /// The cache and the files on this device can be of another archive than the one that is open.
    var isCleanupDue = false
    /// Sign Out of All has still to clear the last address and username.
    var isForgetDue = false
    /// The list could not be read and was not yet made again from the records. Until then none of them is deleted.
    var isRebuildDue = false
    /// The single login of an older version, not taken over yet because the Keychain could not be read.
    var importDue: OldLogin?

    struct OldLogin: Codable, Equatable, Sendable {
        /// What that version kept as the `id` of the login that counts: empty once it was over, nil before logins had one.
        let current: String?
    }

    enum Found: Equatable {
        /// A first start, or the first one after the update.
        case missing
        /// Something is there, but no list that the app can have written.
        case unreadable
        case list(ArchiveList)
    }

    static func read(from defaults: UserDefaults) -> Found {
        guard let value = defaults.object(forKey: key) else { return .missing }
        guard let data = value as? Data, let list = try? JSONDecoder().decode(ArchiveList.self, from: data),
              Set(list.ids).count == list.ids.count, list.open.map(list.ids.contains) != false else { return .unreadable }
        return .list(list)
    }

    enum Written {
        case yes
        /// The settings still hold what they held before.
        case no
        /// Which one the next launch finds is open, so nothing that either one names may be deleted.
        case unsure
    }

    /// `hadList` says whether something was there before, whatever the settings answer now.
    @discardableResult
    func write(to defaults: UserDefaults, hadList: Bool = false) -> Written {
        guard let data = try? JSONEncoder().encode(self) else { return .no }
        let before = defaults.data(forKey: Self.key)
        defaults.set(data, forKey: Self.key)
        if Self.read(from: defaults) == .list(self) { return .yes }
        return defaults.data(forKey: Self.key) == before && (before != nil || !hadList) ? .no : .unsure
    }

    /// Puts `id` where `old` stand, at the place of the first, or at the end, and lets those go.
    mutating func put(_ id: String, inPlaceOf old: [String]) {
        let place = ids.firstIndex(where: old.contains) ?? ids.count
        ids.insert(id, at: place)
        remove(old)
    }

    /// Those logins are over from this write on.
    mutating func remove(_ old: [String]) {
        ids.removeAll(where: old.contains)
        dead.removeAll(where: old.contains)
        if let open, old.contains(open) { self.open = nil }
    }
}
