import Foundation
import Observation
import os

/// Why the sign-in screen is showing instead of the archive.
enum EndReason: Hashable, Sendable {
    /// The stored cookie's expiry date passed; found at launch without asking the server.
    case expired
    /// The server answered 401, or the launch check said the session is gone.
    case ended
}

/// A signed-in session: what the Keychain keeps, and the client that talks with its cookie. Each opening of an archive makes
/// a new one, so what comes late from an older opening never counts for this one, not even for the same archive.
struct Session: Equatable, Sendable {
    var stored: StoredSession
    let client: APIClient
    /// The server has said whether this login may download files. A saved archive opens before it did.
    var isPolicyKnown = true
    /// Which opening this is, for the screens.
    let opening: UUID

    init(stored: StoredSession, client: APIClient, isPolicyKnown: Bool = true) {
        self.stored = stored
        self.client = client
        self.isPolicyKnown = isPolicyKnown
        opening = UUID()
    }

    /// Off until the server allows it.
    var noDownload: Bool { stored.noDownload || !isPolicyKnown }

    static func == (lhs: Session, rhs: Session) -> Bool {
        lhs.stored == rhs.stored && lhs.client === rhs.client && lhs.isPolicyKnown == rhs.isPolicyKnown
    }
}

/// Why connecting or signing in did not get to the archive.
enum SessionError: Error, Equatable, Sendable {
    /// The text is not a server address or share link.
    case invalidAddress
    /// The server has no login mode configured.
    case setupRequired
    /// The server signs people in through a proxy identity header.
    case proxyAuthUnsupported
    /// A sign-in is already in flight; none is ever started twice or retried.
    case busy
    /// There is no server to sign in to yet.
    case noServer
    /// `/api/login` answered 401.
    case wrongCredentials
    /// `/auth/token` answered 401: the share link is invalid, revoked or expired.
    case invalidLink
    /// The pasted link leads to another server than the one on the sign-in page.
    case otherServer
    /// The app guessed https for a local address typed without http:// or https://, and nothing answered.
    case nothingOverHTTPS
    /// This device did not store the new login, so it was not opened.
    case notSaved
    case api(APIError)

    /// The same try can work later. A refused password or link, or a wrong address, stays refused.
    var canRetry: Bool {
        switch self {
        case .nothingOverHTTPS, .notSaved: true
        case let .api(error): error.canRetry
        case .invalidAddress, .setupRequired, .proxyAuthUnsupported, .busy, .noServer, .wrongCredentials, .invalidLink, .otherServer: false
        }
    }

    /// The sentence for the server page, where the address itself can be wrong.
    var connectMessage: String {
        if case let .api(error) = self { error.connectMessage } else { message }
    }

    /// When the server takes another try, if it said so.
    var retryAt: ContinuousClock.Instant? {
        if case let .api(error) = self { error.retryAt } else { nil }
    }

    var message: String {
        switch self {
        case .invalidAddress: String(localized: "session.error.invalidAddress")
        case .setupRequired: String(localized: "api.error.setupRequired")
        case .proxyAuthUnsupported: String(localized: "session.error.proxyAuthUnsupported")
        case .busy: String(localized: "session.error.busy")
        case .noServer: String(localized: "session.error.invalidAddress")
        case .wrongCredentials: String(localized: "session.error.wrongCredentials")
        case .invalidLink: String(localized: "session.error.invalidLink")
        case .otherServer: String(localized: "session.error.otherServer")
        case .nothingOverHTTPS: String(localized: "connect.error.noHTTPS")
        case .notSaved: String(localized: "session.error.notSaved")
        case let .api(error): error.message
        }
    }
}

/// The one owner of session state. The device keeps a list of logins, and one of them at most is open: one client, one
/// cache, one player. The app never creates a server session the user did not ask for, and every way out of an archive
/// runs the same local wipe.
@MainActor @Observable
final class SessionStore {
    enum Phase: Equatable {
        case restoring
        case connect
        /// Archives are saved, and none is open.
        case archives
        case signIn(ServerAddress, prefilledToken: String?, reason: EndReason?)
        case ready(Session)
    }

    /// Where "Add Archive" stands. It runs over whatever `phase` shows and changes nothing of that before the new login
    /// works.
    enum AddStep: Equatable {
        case connect
        /// `row` is the saved archive that needs a new sign-in, when the user came from one.
        case signIn(ServerAddress, prefilledToken: String?, reason: EndReason?, row: String?)
    }

    /// What the user asked for and this device did not do.
    enum Problem: Equatable {
        /// The Keychain does not let the app read that login now.
        case unreadable
        /// The sign-out could not be written, so nobody was signed out.
        case notSignedOut
    }

    /// The sign-in form that a login is sent from. The screen can have moved on before the tap is worked off.
    struct SignInForm: Equatable, Sendable {
        let server: ServerAddress
        let row: String?
    }

    /// An archive whose server did not confirm its sign-out, named as its row was.
    struct Unconfirmed: Equatable, Sendable {
        /// Nil when this device never gave the login.
        let server: ServerAddress?
        let name: String
    }

    private(set) var phase: Phase = .restoring
    private(set) var adding: AddStep?
    var problem: Problem?
    /// True while a sign-in request is in flight.
    private(set) var isSigningIn = false
    /// The check of the open archive could not reach the server. The session is kept; the screen shows a banner.
    private(set) var connectionProblem: APIError?
    /// The archives whose server did not confirm the last sign-out. A session may still be active there.
    private(set) var signOutUnconfirmed: [Unconfirmed] = []

    /// The saved logins, in the order they were added.
    var archives: [SavedArchive] { list.ids.map(row) }
    /// The one that is open now.
    var openArchive: String? { if let session, !session.isDemo { session.stored.id } else { nil } }
    /// The archive that the sign-in screen is about, when it is about a saved one.
    var signInArchive: SavedArchive? {
        if case let .signIn(_, _, _, row) = adding { return row.flatMap(archive) }
        return adding == nil ? phaseArchive : nil
    }
    /// The same for the sign-in screen under the add flow.
    var phaseArchive: SavedArchive? {
        if case .signIn = phase { signInRow.flatMap(archive) } else { nil }
    }

    /// The last server address, to prefill the connect screen. Not before the list has said whether it is to be forgotten.
    var lastServer: String? { phase == .restoring ? nil : defaults.string(forKey: Keys.lastServer) }
    /// The last account name, to prefill the sign-in screen of its own server.
    func lastUsername(on server: ServerAddress) -> String? {
        phase != .restoring && isLast(server) ? defaults.string(forKey: Keys.lastUsername) : nil
    }
    private func isLast(_ server: ServerAddress) -> Bool {
        defaults.string(forKey: Keys.lastServer).flatMap { ServerAddress.parse($0)?.address } == server
    }

    /// The downloaded files of the session.
    @ObservationIgnored let files: FileStore

    private var list = ArchiveList()
    /// The settings have held a list, whatever they answer now.
    @ObservationIgnored private var wasWritten = false
    /// Nobody could check the last write.
    @ObservationIgnored private var isUnsure = false
    /// What the records say, without the cookies. A login whose record cannot be read has none.
    private var rows: [String: SavedArchive] = [:]
    /// The saved archive that the sign-in screen of `phase` is about.
    private var signInRow: String?

    @ObservationIgnored private let vault: any SessionVault
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let configuration: URLSessionConfiguration
    @ObservationIgnored private let cache: URLCache
    @ObservationIgnored private let recheck: Duration
    @ObservationIgnored let now: () -> Date
    @ObservationIgnored private var stopSteps: [@MainActor () async -> Void] = []
    @ObservationIgnored private var wipeSteps: [@MainActor () async -> Void] = []
    /// The end of the last session, on the server and here. Everything that ends one or starts one waits for it.
    @ObservationIgnored private var teardown: Task<Void, Never>?
    /// Asks the server of the open archive again, after it did not answer.
    @ObservationIgnored private var rechecking: Task<Void, Never>?
    /// The number of the user's last step from one archive or sign-in to another. A probe or a sign-in that an older step
    /// began moves nothing any more, however late its answer comes.
    @ObservationIgnored private var turn = 0
    /// The servers that asked to wait before the next sign-in, and before the next `GET /api/auth/check`, whoever sends it.
    /// Each try makes its own client, so the store remembers.
    @ObservationIgnored private var signInHolds = Holds<ServerAddress>()
    @ObservationIgnored private var checkHolds = Holds<ServerAddress>()
    /// The pauses of all other routes, for each login: every opening makes a new client.
    @ObservationIgnored private var routeHolds: [Account: APIClient.RouteHolds] = [:]
    private struct Account: Hashable { let server: ServerAddress, username: String? }

    private static let log = Logger(subsystem: "io.github.geiserx.tgarchive", category: "session")

    private enum Keys {
        static let lastServer = "lastServer"
        static let lastUsername = "lastUsername"
        static let installMarker = "installMarker"
        /// Of the versions that kept one login: the `id` of the one that a launch may bring back, empty once it is over.
        static let currentLogin = "currentLogin"
        /// What stands there once this install has written a list. No login has this `id`.
        static let hasList = "list"
    }

    private enum Credential {
        case password(username: String, password: String)
        case token(String)
    }

    /// `recheck` is the wait before the first new question to a server that did not answer the check.
    init(vault: any SessionVault = KeychainStore(), defaults: UserDefaults = .standard,
         configuration: URLSessionConfiguration = .default, cache: URLCache = APIClient.sharedCache,
         files: FileStore = .shared, recheck: Duration = .seconds(5), now: @escaping () -> Date = Date.init) {
        self.vault = vault
        self.defaults = defaults
        self.configuration = configuration
        self.cache = cache
        self.files = files
        self.recheck = recheck
        self.now = now
    }

    /// Adds a step that stops the session's own work. It runs as soon as the session is over, before the sign-out call
    /// to the server, which can take seconds, and again when the wipe starts.
    func addStopStep(_ step: @escaping @MainActor () async -> Void) {
        stopSteps.append(step)
    }

    /// Adds a step to the local wipe that runs whenever an archive is left: the media loader's purge.
    func addWipeStep(_ step: @escaping @MainActor () async -> Void) {
        wipeSteps.append(step)
    }

    private var session: Session? { if case let .ready(session) = phase { session } else { nil } }

    func archive(_ id: String) -> SavedArchive? { list.ids.contains(id) ? row(id) : nil }
    private func row(_ id: String) -> SavedArchive {
        var row = rows[id] ?? SavedArchive(id: id, record: nil)
        row.hasEnded = list.dead.contains(id)
        return row
    }

    // MARK: - Launch

    /// Reads the saved logins and opens the one that was open. Never signs in on its own, so a launch never spends one of
    /// the user's server sessions, and asks no server but that one's.
    func restore() async {
        var found = ArchiveList.read(from: defaults)
        if found == .missing, isListLost { found = .unreadable }
        wasWritten = found != .missing
        switch found {
        case let .list(saved): list = saved
        // Nobody knows any more what was over, nor whether Sign Out of All was still to clear the address and the name.
        case .unreadable:
            (list.isRebuildDue, list.isForgetDue) = (true, true)
            // The update did not get as far as a list that can be read, so the old login is still its own.
            if let current = defaults.string(forKey: Keys.currentLogin), current != Keys.hasList { list.importDue = .init(current: current) }
        case .missing: break
        }
        forgetIfDue()
        // When the Keychain does not let a new install clean up, nothing but what this install itself saved may open.
        if !defaults.bool(forKey: Keys.installMarker), !(await cleanUpAfterReinstall()), found == .missing {
            phase = .connect
            return
        }
        if found == .missing {
            list.importDue = ArchiveList.OldLogin(current: defaults.string(forKey: Keys.currentLogin))
        }
        importOldLogin()
        if list.isRebuildDue { rebuild() } else { deleteUnlisted() }
        readRecords()
        // What a sign-out left when the app was closed in the middle of it, or in an older version.
        forgetUnused()
        await resume()
    }

    /// Whether this install had a list that is gone now.
    private var isListLost: Bool {
        defaults.bool(forKey: Keys.installMarker) && defaults.string(forKey: Keys.currentLogin) == Keys.hasList
    }

    /// The Keychain outlives the app, so the first launch of a new install releases every session a previous install left
    /// behind. One that cannot be released does not keep the others. False when the Keychain does not let it: the next
    /// launch tries again.
    private func cleanUpAfterReinstall() async -> Bool {
        var isDone = true
        var left: [(String, StoredSession?)] = []
        do {
            for name in try vault.names() where !list.ids.contains(name) {
                do { left.append((name, try vault.load(name))) } catch { isDone = false }
            }
        } catch {
            Self.log.error("cleanup after a reinstall failed: \(String(describing: error), privacy: .public)")
            return false
        }
        await withTaskGroup(of: Void.self) { group in
            for case let (_, record?) in left { group.addTask { _ = await self.logout(record) } }
        }
        for (name, _) in left where !deleteRecord(name) { isDone = false }
        if isDone { defaults.set(true, forKey: Keys.installMarker) }
        return isDone
    }

    /// Takes over the login of a version that kept only one, if that version would still have restored it. Its record stays
    /// where it is and the list gets it in one write, so an app that is closed on the way finds the old state or the new
    /// one. While the Keychain cannot be read the import stays due.
    private func importOldLogin() {
        guard let due = list.importDue else { return defaults.set(Keys.hasList, forKey: Keys.currentLogin) }
        var next = list
        next.importDue = nil
        let record: StoredSession?
        do {
            record = try vault.load(oldRecordName)
        } catch {
            Self.log.error("keychain read failed: \(String(describing: error), privacy: .public)")
            update { $0 = list }
            return
        }
        // That version noted another id, or an empty one, once the login was over.
        if let record, record.id == due.current {
            // One that was added while the old one could not be read is newer.
            let isThere = list.ids.contains { id in (try? vault.load(id)).flatMap { $0 }?.isSameLogin(as: record) == true }
            if !isThere {
                if next.ids.isEmpty { next.open = oldRecordName }
                next.ids.insert(oldRecordName, at: 0)
            }
        }
        // Over for good from here on, also for a launch that finds no list.
        update(evenUnsaved: true) { $0 = next }
    }

    /// The records that the list does not name, whatever step they are left from.
    private func deleteUnlisted() {
        for id in (try? vault.names()) ?? [] where !list.ids.contains(id) {
            if id == oldRecordName, list.importDue != nil { continue }
            deleteRecord(id)
        }
    }

    /// Makes a list that cannot be read any more again from the records, in one write. Any of them can be of a login that
    /// was signed out, so each needs a new sign-in, and nothing opens. While the Keychain does not name them, this stays due.
    private func rebuild() {
        guard let names = try? vault.names() else { return }
        update(evenUnsaved: true) {
            let found = names.filter { [ids = $0.ids] in !ids.contains($0) }
            $0.ids += found
            $0.dead += found
            $0.isRebuildDue = false
        }
    }

    /// Reads each record on its own, so one that fails takes no other with it.
    private func readRecords() {
        for id in list.ids {
            do {
                if let record = try vault.load(id) {
                    rows[id] = SavedArchive(id: id, record: record)
                } else {
                    // A backup that came to another device brings the list and no logins.
                    update(evenUnsaved: true) { $0.remove([id]) }
                }
            } catch {
                Self.log.error("keychain read failed: \(String(describing: error), privacy: .public)")
            }
        }
        for archive in archives where list.dead.contains(archive.id) || archive.login?.isExpired(at: now()) == true {
            removeCookie(of: archive.id)
        }
    }

    /// The app is in front again: what this device did not give before can be there now.
    func returnToFront() {
        readListAgain()
        readMissingRows()
    }

    private func readMissingRows() {
        for id in list.ids where rows[id]?.login == nil {
            guard let record = (try? vault.load(id)) ?? nil else { continue }
            rows[id] = SavedArchive(id: id, record: record)
            if isOver(record, id: id) { removeCookie(of: id) }
        }
        forgetUnused()
    }

    /// After a write that nobody could check, the settings can hold a newer list than the one here. It is taken over before
    /// anything is chosen from it. An archive that it does not name any more was signed out or replaced, so it ends now.
    /// False while the settings do not give it.
    @discardableResult
    private func readListAgain() -> Bool {
        guard isUnsure else { return true }
        guard case let .list(saved) = ArchiveList.read(from: defaults) else { return false }
        // What an update or a damaged list still owes is not over.
        let gone = saved.isRebuildDue ? [] : list.ids.filter { !saved.ids.contains($0) && ($0 != oldRecordName || saved.importDue == nil) }
        let logins = lasting(gone), open = openArchive.map(gone.contains) == true ? session : nil
        (list, isUnsure) = (saved, false)
        forgetIfDue()
        for id in gone {
            rows[id] = nil
            deleteRecord(id)
        }
        readMissingRows()
        if open != nil {
            rechecking?.cancel()
            connectionProblem = nil
        }
        if open != nil || phase == .archives { phase = nothingOpen }
        if !gone.isEmpty { startTearDown { await self.end(logins, andLeave: open) } }
        return !isUnsure
    }

    /// Shows the archive that was open, or the list, or the connect screen.
    private func resume() async {
        guard let id = list.open, let archive = archive(id) else {
            // An app that was closed in the middle of a sign-out has left them.
            if list.importDue == nil { await tearDown { await self.wipe(client: nil) } }
            phase = nothingOpen
            return
        }
        if archive.needsSignIn(at: now()) {
            phase = .signIn(archive.login!.server, prefilledToken: nil, reason: archive.endReason(at: now()))
            signInRow = id
            // The screen shows by now, so the user can have moved on in the meantime.
            let mine = turn
            await tearDown { await self.wipe(client: nil) }
            if mine == turn { askWhetherOpenAgain(archive) }
            return
        }
        // The session can be there and not readable now, so everything of it stays.
        guard let record = (try? vault.load(id)) ?? nil, !isOver(record, id: id) else {
            phase = .archives
            return
        }
        rows[id] = SavedArchive(id: id, record: record)
        await show(record, as: id)
    }

    /// No request is sent for such a login. The row can have missed it while its record could not be read.
    private func isOver(_ record: StoredSession, id: String) -> Bool {
        list.dead.contains(id) || SavedArchive(id: id, record: record).needsSignIn(at: now())
    }

    private var nothingOpen: Phase { list.ids.isEmpty ? .connect : .archives }

    /// The user closed the launch check's banner.
    func dismissConnectionProblem() {
        connectionProblem = nil
    }

    // MARK: - Opening a saved archive

    /// Switches to a saved archive. No server hears of it but its own. One whose session is over asks for a new sign-in,
    /// over the archive that is open, if there is one.
    func open(_ id: String) async {
        guard phase != .restoring else { return }
        readListAgain()
        guard let archive = archive(id) else { return }
        if openArchive == id {
            // Its cookie can have expired since it was opened.
            if archive.needsSignIn(at: now()) { await sessionEnded() }
            return
        }
        turn += 1
        if archive.needsSignIn(at: now()) {
            removeCookie(of: id)
            askForSignIn(archive)
            return
        }
        // Read before anything is closed: a login that cannot be read changes nothing.
        let record: StoredSession
        do {
            guard let found = try vault.load(id) else {
                update(evenUnsaved: true) { $0.remove([id]) }
                problem = .unreadable
                if session == nil { phase = nothingOpen }
                return
            }
            record = found
        } catch {
            Self.log.error("keychain read failed: \(String(describing: error), privacy: .public)")
            problem = .unreadable
            return
        }
        rows[id] = SavedArchive(id: id, record: record)
        if isOver(record, id: id) {
            removeCookie(of: id)
            if let archive = self.archive(id) { askForSignIn(archive) }
            return
        }
        // One write: from here on the next launch opens this one, and clears what the other left before it does. Without it
        // nothing is closed.
        guard update({ ($0.open, $0.isCleanupDue) = (id, true) }) == .yes else {
            problem = .unreadable
            return
        }
        await leave()
        await show(record, as: id)
    }

    private func askForSignIn(_ archive: SavedArchive) {
        guard let login = archive.login else { return }
        let reason = archive.endReason(at: now())
        if session != nil {
            adding = .signIn(login.server, prefilledToken: nil, reason: reason, row: archive.id)
        } else {
            phase = .signIn(login.server, prefilledToken: nil, reason: reason)
            signInRow = archive.id
        }
        askWhetherOpenAgain(archive)
    }

    /// A server without a login that began to ask for one can have stopped. While its sign-in shows it is asked, and when
    /// it is open again so is the archive.
    private func askWhetherOpenAgain(_ archive: SavedArchive) {
        guard archive.isOpenServer, let server = archive.login?.server, checkHolds.error(for: server) == nil else { return }
        let mine = turn
        Task {
            let probe = makePassingClient(server)
            defer { probe.urlSession.finishTasksAndInvalidate() }
            let check: AuthCheck
            do throws(APIError) {
                check = try await probe.get(.authCheck)
            } catch {
                _ = checkHolds.add(error, for: server)
                return
            }
            guard !check.authRequired, mine == turn, !isSigningIn, signInArchive?.id == archive.id,
                  update({ $0.dead.removeAll { $0 == archive.id } }) == .yes else { return }
            adding = nil
            await open(archive.id)
        }
    }

    /// Takes the open archive off the screen and clears everything of it here. Its server hears nothing.
    private func leave() async {
        let client = session?.client
        phase = .restoring
        connectionProblem = nil
        await tearDown {
            await self.stopWork()
            await self.wipe(client: client)
        }
    }

    /// The one way a saved archive opens: what another one left is cleared first, then it shows at once, with downloads off,
    /// and its server is asked behind it.
    private func show(_ found: StoredSession, as id: String) async {
        // One from a version that kept a single login carries another name than its record.
        var record = found
        record.id = id
        let mine = turn
        if list.isCleanupDue { await tearDown { await self.wipe(client: nil) } }
        guard mine == turn, phase == .restoring else { return }
        guard list.open == id else { return phase = nothingOpen }
        remember(record.server, username: record.accountName)
        connectionProblem = nil
        signInRow = nil
        let session = Session(stored: record, client: makeClient(record), isPolicyKnown: false)
        phase = .ready(session)
        if let hold = checkHolds.error(for: record.server) {
            connectionProblem = hold
        } else if await verify(session, isFirst: true) {
            return
        }
        verifyLater(session)
    }

    /// Asks the server whether the session lasts and whether it may download files. False when it did not say.
    private func verify(_ session: Session, isFirst: Bool) async -> Bool {
        let server = session.stored.server
        do {
            let check: AuthCheck = try await session.client.get(.authCheck)
            // The archive can have been left, and even opened again, while the answer was on its way.
            guard self.session?.client === session.client else { return true }
            if check.authRequired && !check.authenticated {
                // A server that lost its login setup says nothing about this login.
                if check.setupRequired == true || check.proxyAuth == true {
                    if isFirst { connectionProblem = check.setupRequired == true ? .setupRequired : .proxyAuthUnsupported }
                    return false
                }
                await sessionEnded(session.client)
                return true
            }
            connectionProblem = nil
            // A server that says nothing about downloads has not allowed them.
            if let noDownload = check.noDownload { confirm(noDownload: noDownload) }
            return true
        } catch {
            // What a server asks for holds for whoever asks it next, also once this archive is left.
            let error = error == .unauthorized ? error : checkHolds.add(error, for: server)
            guard self.session?.client === session.client else { return true }
            if error == .unauthorized {
                await sessionEnded(session.client)
                return true
            }
            if isFirst, !error.isCancellation { connectionProblem = error }
            return false
        }
    }

    /// The policy belongs to the login, so its record keeps the last answer.
    private func confirm(noDownload: Bool) {
        guard var session else { return }
        let changed = session.stored.noDownload != noDownload
        session.stored.noDownload = noDownload
        session.isPolicyKnown = true
        phase = .ready(session)
        guard changed, let id = session.stored.id else { return }
        do {
            try vault.save(session.stored, as: id)
        } catch {
            Self.log.error("keychain write failed: \(String(describing: error), privacy: .public)")
        }
        rows[id] = SavedArchive(id: id, record: session.stored)
    }

    /// Downloads stay off until the server has said that they are allowed, so an archive that opened without a connection
    /// asks again by itself, ever more rarely.
    private func verifyLater(_ session: Session) {
        rechecking?.cancel()
        rechecking = Task { [weak self, recheck] in
            var wait = recheck
            while !Task.isCancelled {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled, let self, self.session?.client === session.client else { return }
                if self.checkHolds.error(for: session.stored.server) == nil, await self.verify(session, isFirst: false) { return }
                wait = min(wait * 2, .seconds(60))
            }
        }
    }

    // MARK: - Connect and sign in

    /// "Add Archive": the connect and sign-in screens over whatever shows now. The open archive goes on.
    func startAdding() {
        guard phase != .restoring, session?.isDemo != true else { return }
        turn += 1
        adding = .connect
    }

    /// The user leaves the sign-in screen of `phase` for another server. An answer about that screen that still comes opens nothing.
    func changeServer() { turn += 1 }

    /// Another server than the one on the sign-in screen of the add flow.
    func changeServerToAdd() {
        guard adding != nil else { return }
        turn += 1
        adding = .connect
    }

    /// An answer that still comes opens nothing, and the session it made is released.
    func cancelAdding() {
        guard adding != nil else { return }
        turn += 1
        adding = nil
    }

    /// Whether a connect or a sign-in runs in the add flow. While an archive is open it always does.
    private var isAdding: Bool { adding != nil || session != nil }

    /// Probes the typed or pasted address and moves to the next step: sign-in, or the archive itself when the
    /// server runs in anonymous mode. Cancelled, it changes nothing, however late the server answers.
    func connect(_ text: String) async throws(SessionError) {
        guard let parsed = ServerAddress.parse(text) else { throw .invalidAddress }
        if let hold = checkHolds.error(for: parsed.address) { throw .api(hold) }
        turn += 1
        let mine = turn
        let probe = makePassingClient(parsed.address)
        defer { probe.urlSession.finishTasksAndInvalidate() }
        let check: AuthCheck
        do {
            check = try await probe.get(.authCheck)
        } catch {
            switch checkHolds.add(error, for: parsed.address) {
            case .decoding, .notFound: throw .api(.notAnArchiveServer)
            // Never tried over http instead: a password would then go unprotected without the user's choice.
            case .transport where !parsed.hasScheme && parsed.address.allowsPlainHTTP
                && !error.isCertificate && !error.isCancellation && !error.isOffline: throw .nothingOverHTTPS
            case let error: throw .api(error)
            }
        }
        if check.setupRequired == true { throw .setupRequired }
        if check.proxyAuth == true { throw .proxyAuthUnsupported }
        await teardown?.value
        if Task.isCancelled || mine != turn { throw .api(.transport(.cancelled)) }
        if !check.authRequired {
            try await adopt(Self.anonymous(at: parsed.address, noDownload: check.noDownload), inPlaceOf: nil)
            return
        }
        if isAdding {
            adding = .signIn(parsed.address, prefilledToken: parsed.token, reason: nil, row: nil)
        } else {
            signInRow = nil
            phase = .signIn(parsed.address, prefilledToken: parsed.token, reason: nil)
        }
    }

    /// What fills in the connect and sign-in screens. A name used on one server is never offered to another.
    private func remember(_ server: ServerAddress, username: String?) {
        if !isLast(server) { defaults.removeObject(forKey: Keys.lastUsername) }
        defaults.set(server.baseURL.absoluteString, forKey: Keys.lastServer)
        if let username { defaults.set(username, forKey: Keys.lastUsername) }
    }

    /// `form` is where it was typed: a login never goes to the server of another one.
    func signIn(username: String, password: String, from form: SignInForm? = nil) async throws(SessionError) {
        try await signIn(with: .password(username: username, password: password), from: form)
    }

    /// The token is sent exactly as given: the server only needs a non-empty string.
    func signIn(token: String, from form: SignInForm? = nil) async throws(SessionError) {
        try await signIn(with: .token(token), from: form)
    }

    /// "Try the demo": opens the invented archive bundled in the app, while no archive is open. It signs nobody out and
    /// nothing of it is stored, so a relaunch shows the list or the connect screen. Cancelled, it opens nothing.
    func startDemo() async throws(SessionError) {
        guard session == nil, adding == nil else { throw .busy }
        turn += 1
        let mine = turn
        await teardown?.value
        await tearDown { await self.wipe(client: nil) }
        if Task.isCancelled || mine != turn { throw .api(.transport(.cancelled)) }
        // The demo's own files are cleared at its end, or at the next launch.
        update { ($0.open, $0.isCleanupDue) = (nil, true) }
        let stored = StoredSession(server: DemoArchive.address, cookie: nil, cookieExpires: nil, username: nil,
                                   role: .anonymous, noDownload: false)
        connectionProblem = nil
        phase = .ready(Session(stored: stored, client: DemoArchive.client()))
    }

    /// Where a sign-in goes.
    var signInServer: ServerAddress? {
        switch (adding, phase) {
        case let (.signIn(server, _, _, _), _): server
        case (.connect, _): nil
        case let (nil, .signIn(server, _, _)): server
        case let (nil, .ready(session)): session.stored.server
        case (nil, _): nil
        }
    }

    private func signIn(with credential: Credential, from form: SignInForm?) async throws(SessionError) {
        guard !isSigningIn else { throw .busy }
        guard let server = signInServer else { throw .noServer }
        if let form, form != SignInForm(server: server, row: signInArchive?.id) { throw .api(.transport(.cancelled)) }
        // A login that cannot be checked now would only spend one of the user's sessions.
        if let hold = signInHolds.error(for: server) ?? checkHolds.error(for: server) { throw .api(hold) }
        isSigningIn = true
        defer { isSigningIn = false }
        let mine = turn
        let row = signInArchive?.id

        await teardown?.value
        if mine != turn { throw .api(.transport(.cancelled)) }
        // The server can have asked for a pause meanwhile.
        if let hold = signInHolds.error(for: server) ?? checkHolds.error(for: server) { throw .api(hold) }

        let client = makePassingClient(server)
        defer { client.urlSession.finishTasksAndInvalidate() }
        let answer: Result<LoginResponse, APIError>
        let cookie: HTTPCookie?
        do {
            switch credential {
            case let .password(username, password):
                (answer, cookie) = try await client.answer(to: .login, body: LoginBody(username: username, password: password))
            case let .token(token):
                (answer, cookie) = try await client.answer(to: .tokenLogin, body: TokenBody(token: token))
            }
        } catch {
            // A 401 from a login route is about what the user typed, never about a session.
            guard error == .unauthorized else { throw .api(signInHolds.add(error, for: server)) }
            switch credential {
            case .password: throw .wrongCredentials
            case .token: throw .invalidLink
            }
        }

        guard let cookie else {
            if mine != turn { throw .api(.transport(.cancelled)) }
            // `/api/login` on a server in anonymous mode answers 200 with a message and sets no cookie.
            if case let .success(response) = answer, response.message != nil {
                var check: AuthCheck?, needsLogin = false
                do {
                    check = try await client.get(.authCheck)
                    needsLogin = check?.authRequired == true
                } catch {
                    needsLogin = error == .unauthorized
                    _ = checkHolds.add(error, for: server)
                }
                if mine != turn { throw .api(.transport(.cancelled)) }
                if !needsLogin {
                    let noDownload = check?.noDownload ?? response.noDownload
                    try await adopt(Self.anonymous(at: server, noDownload: noDownload), inPlaceOf: row,
                                    isPolicyKnown: check != nil || noDownload != nil)
                    return
                }
            }
            throw .api(.decoding("no session cookie in the sign-in answer"))
        }

        let signedIn = makePassingClient(server, cookie: cookie.value)
        defer { signedIn.urlSession.finishTasksAndInvalidate() }
        let check: AuthCheck, response: LoginResponse
        do throws(APIError) {
            response = try answer.get()
            // The user left this try while the server signed them in.
            if mine != turn { throw .transport(.cancelled) }
            if let hold = checkHolds.error(for: server) { throw hold }
            check = try await signedIn.get(.authCheck)
            if mine != turn { throw .transport(.cancelled) }
            if !check.authenticated { throw .unauthorized }
        } catch {
            // Known before the sign-out, which can take a while.
            let error = checkHolds.add(error, for: server)
            _ = await logout(using: signedIn)
            throw .api(error)
        }

        var stored = StoredSession(
            server: server,
            cookie: cookie.value,
            cookieExpires: cookie.expiresDate,
            username: check.username ?? response.username,
            role: StoredSession.Role(serverRole: check.role ?? response.role),
            noDownload: check.noDownload ?? response.noDownload ?? true
        )
        var typed: String?
        switch credential {
        case let .password(username, _): typed = username
        case let .token(token): stored.linkFingerprint = StoredSession.fingerprint(ofToken: token)
        }
        try await adopt(stored, inPlaceOf: row, username: typed) { _ = await self.logout(using: signedIn) }
    }

    /// A server that says nothing about downloads has not allowed them.
    private static func anonymous(at server: ServerAddress, noDownload: Bool?) -> StoredSession {
        StoredSession(server: server, cookie: nil, cookieExpires: nil, username: nil, role: .anonymous, noDownload: noDownload ?? true)
    }

    private func sameLogins(as record: StoredSession) -> [String] {
        list.ids.filter { rows[$0]?.login?.isSameLogin(as: record) == true }
    }

    /// Saves a login that the server has just confirmed, and opens it. It takes the place of the row it was asked for from,
    /// and of an older one for the same login, whose session the server is then asked to end.
    ///
    /// The order holds at every step for an app that is closed there: the record is written first and changes nothing yet,
    /// one write of the list then puts it in and takes the old ones out, and only after it is anything of them deleted.
    ///
    /// `release` ends the new session when the login is not saved. When it is not known whether it was, both logins stay as
    /// they are, and the next launch goes by the list that it finds.
    private func adopt(_ login: StoredSession, inPlaceOf row: String?, username: String? = nil, isPolicyKnown: Bool = true,
                       release: () async -> Void = {}) async throws(SessionError) {
        guard readListAgain() else {
            await release()
            throw .notSaved
        }
        // One that could not be read before can be the same login.
        readMissingRows()
        let id = UUID().uuidString
        var record = login
        (record.id, record.added) = (id, now())
        let old = Set([row].compactMap(\.self) + sameLogins(as: record)).filter { archive($0) != nil }
        let replaced = lasting(Array(old)).compactMap(\.login)
        do {
            try vault.save(record, as: id)
            guard try vault.load(id) == record else { throw SessionError.notSaved }
        } catch {
            Self.log.error("keychain write failed: \(String(describing: error), privacy: .public)")
            deleteRecord(id)
            await release()
            throw .notSaved
        }
        let written = update {
            $0.put(id, inPlaceOf: Array(old))
            ($0.open, $0.isCleanupDue) = (id, true)
        }
        guard written == .yes else {
            if written == .no {
                deleteRecord(id)
                await release()
            }
            throw .notSaved
        }
        rows[id] = SavedArchive(id: id, record: record)
        turn += 1
        let mine = turn
        let gone = old.compactMap { rows[$0]?.login }
        for id in old {
            rows[id] = nil
            deleteRecord(id)
        }
        signOutUnconfirmed.removeAll { $0.server == record.server }
        remember(record.server, username: username ?? record.accountName)
        // A share link and an open server have no name, so one of an earlier login on the same server can still be there.
        if username == nil, record.accountName == nil { forgetUnused(after: gone) }
        // It is saved, so a cancel that comes now is too late: the flow is over before anything is waited for.
        adding = nil
        signInRow = nil
        await leave()
        // Its own sign-out can have come meanwhile.
        if mine == turn, list.open == id {
            let session = Session(stored: record, client: makeClient(record), isPolicyKnown: isPolicyKnown)
            phase = .ready(session)
            if !isPolicyKnown { verifyLater(session) }
        } else if mine == turn {
            phase = nothingOpen
        }
        // Not waited for: the new archive is open, and the old session has no other use.
        for record in replaced { Task { _ = await self.logout(record) } }
    }

    /// Runs the end of a session after the one before it, so none of them ever meets a newer session.
    private func tearDown(_ work: @escaping @MainActor () async -> Void) async { await startTearDown(work).value }

    @discardableResult
    private func startTearDown(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let last = teardown
        let task = Task {
            await last?.value
            await work()
        }
        teardown = task
        return task
    }

    // MARK: - Sign out and session end

    /// Ends the open archive: tells the server, then wipes everything local. For the demo it is Exit Demo.
    func signOut() async {
        guard let session else { return }
        if session.isDemo { await exitDemo() } else if let id = session.stored.id { await signOut(id) }
    }

    /// Settings' Sign Out (Disconnect on an open server), for the archive that the question named, whichever is open by now.
    /// The server is told, and everything local goes whatever it answers. Without its word the session may last there
    /// until it expires.
    func signOut(_ id: String) async {
        readListAgain()
        guard let session, session.stored.id == id else {
            if let archive = archive(id) { await signOutClosed(archive) }
            return
        }
        let stored = session.stored, logins = lasting([id])
        guard takeOut(id) else { return }
        turn += 1
        rechecking?.cancel()
        // The next screen shows while the server is still asked: an older answer says nothing about this session.
        signOutUnconfirmed = []
        signInRow = nil
        phase = list.ids.isEmpty && stored.role != .anonymous
            ? .signIn(stored.server, prefilledToken: nil, reason: nil) : nothingOpen
        await tearDown { await self.end(logins, andLeave: session) }
    }

    /// Asks the servers of signed-out logins to end their sessions, all together, and names the ones that did not confirm it.
    /// For an open archive its work stops before that, and what it left here goes after it.
    private func end(_ logins: [Ending], andLeave open: Session? = nil) async {
        if open != nil { await stopWork() }
        let silent = await withTaskGroup(of: Int?.self) { group in
            for (place, login) in logins.enumerated() { group.addTask { if let login = login.login, await self.logout(login) { nil } else { place } } }
            var silent: [Int] = []
            for await place in group { if let place { silent.append(place) } }
            return silent.sorted()
        }
        signOutUnconfirmed += silent.map { logins[$0].notice }
        if let open { await wipe(client: open.client) }
    }

    /// Takes a login out of use for good: from here on no launch brings it back. For that the list has to be written or the
    /// record deleted. When this device does neither, or does not say, the login stays and the app says so.
    private func takeOut(_ id: String) -> Bool {
        let change: (inout ArchiveList) -> Void = {
            $0.isCleanupDue = $0.isCleanupDue || $0.open == id
            $0.remove([id])
        }
        let written = update(change)
        guard written != .unsure, deleteRecord(id) || written == .yes else {
            problem = .notSignedOut
            return false
        }
        if written == .no { update(evenUnsaved: true, change) }
        let gone = rows.removeValue(forKey: id)?.login
        forgetUnused(after: [gone].compactMap(\.self))
        return true
    }

    /// With archives left, only the address and the username of one of them are kept to fill in. After the last one they
    /// stay for the next sign-in. One that this device does not give now can be the one that they belong to, so then they
    /// wait for it, unless they are of a login that was just signed out or replaced. Another name than its own is not.
    private func forgetUnused(after gone: [StoredSession] = []) {
        guard !list.ids.isEmpty else { return }
        let isAllRead = list.importDue == nil && !list.isRebuildDue && list.ids.allSatisfy { rows[$0]?.login != nil }
        let last = defaults.string(forKey: Keys.lastUsername)
        guard isAllRead || gone.contains(where: { isLast($0.server) && (last.map($0.canBe) ?? true) }) else { return }
        let there = list.ids.compactMap { rows[$0]?.login }.filter { isLast($0.server) }
        // Each on its own: an app closed between the two finishes at the next launch.
        if let last, !there.contains(where: { $0.canBe(last) }) {
            defaults.removeObject(forKey: Keys.lastUsername)
        }
        if there.isEmpty, defaults.string(forKey: Keys.lastServer) != nil { defaults.removeObject(forKey: Keys.lastServer) }
    }

    /// Ends a saved login without opening it. Only its own server is asked, and only when there is a session to end.
    private func signOutClosed(_ archive: SavedArchive) async {
        let logins = lasting([archive.id])
        guard takeOut(archive.id) else { return }
        signOutUnconfirmed = []
        if case let .signIn(_, _, _, row) = adding, row == archive.id { cancelAdding() }
        if session == nil, phase == .archives && list.ids.isEmpty || signInRow == archive.id {
            turn += 1
            signInRow = nil
            phase = nothingOpen
        }
        await end(logins)
    }

    /// A login that is about to be deleted while its session may last on the server: the record with the cookie to end, or
    /// nil when the Keychain does not give it, so that nobody can end the session. And how a notice names it.
    private typealias Ending = (login: StoredSession?, notice: Unconfirmed)

    /// Those of these logins whose session is not over, also of ones that the list does not name yet.
    private func lasting(_ ids: [String]) -> [Ending] {
        let unlisted = ids.filter { !list.ids.contains($0) }
        let texts = ArchiveText.all(archives + unlisted.map { SavedArchive(id: $0, record: (try? vault.load($0)) ?? nil) })
        return ids.compactMap { id in
            let row = row(id), open = session?.stored.id == id ? session?.stored : nil
            let login = open ?? (try? vault.load(id)) ?? nil
            let isOver = login.map { isOver($0, id: id) } ?? (row.hasEnded || row.isOpenServer || row.needsSignIn(at: now()))
            return isOver ? nil : (login, Unconfirmed(server: (login ?? row.login)?.server, name: texts[id]?.name ?? ""))
        }
    }

    /// The records of logins that an update or a damaged list still owes. One that this device does not name is there too.
    private var owed: [String] {
        if list.isRebuildDue { return ((try? vault.names()) ?? [oldRecordName]).filter { !list.ids.contains($0) } }
        guard let due = list.importDue, due.current != "" else { return [] }
        do {
            guard let old = try vault.load(oldRecordName), old.id == due.current else { return [] }
        } catch {
            Self.log.error("keychain read failed: \(String(describing: error), privacy: .public)")
        }
        return [oldRecordName]
    }

    /// Ends every saved login. One write puts them all out of use, so an app that is closed right after it brings none back;
    /// when that write fails nobody is signed out. The servers are asked together, and a dead one holds up no other.
    func signOutOfAll() async {
        guard readListAgain() else {
            problem = .notSignedOut
            return
        }
        readMissingRows()
        let ids = list.ids + owed
        guard !ids.isEmpty else { return }
        let logins = lasting(ids), open = session
        guard update({
            $0.remove(ids)
            // This is what a person does before the device goes to someone else.
            ($0.isCleanupDue, $0.isForgetDue) = (true, true)
            // And the rest of it never comes back.
            ($0.importDue, $0.isRebuildDue) = (nil, false)
        }) == .yes else {
            problem = .notSignedOut
            return
        }
        turn += 1
        rechecking?.cancel()
        rows = [:]
        // The notices of earlier sign-outs stay: those archives are not among these.
        (adding, signInRow) = (nil, nil)
        forgetIfDue()
        phase = .connect
        for id in ids + [oldRecordName] { deleteRecord(id) }
        await tearDown {
            await self.stopWork()
            await self.end(logins)
            await self.wipe(client: open?.client)
        }
    }

    /// Also at a launch: the app can be closed right after the write that took the logins out of use.
    private func forgetIfDue() {
        guard list.isForgetDue else { return }
        defaults.removeObject(forKey: Keys.lastServer)
        defaults.removeObject(forKey: Keys.lastUsername)
        update { $0.isForgetDue = false }
    }

    private func exitDemo() async {
        turn += 1
        let client = session?.client
        phase = nothingOpen
        await tearDown {
            await self.stopWork()
            await self.wipe(client: client)
        }
    }

    /// The server ended the session: a 401 from any route other than sign-in, or the check. Only the open archive is
    /// affected, and it stays in the list for a new sign-in. A burst of 401s from parallel loads makes one transition, and
    /// a late 401 from an older opening's client is ignored.
    func sessionEnded(_ client: APIClient? = nil) async {
        guard let session else { return }
        if let client, client !== session.client { return }
        rechecking?.cancel()
        connectionProblem = nil
        phase = .signIn(session.stored.server, prefilledToken: nil, reason: session.stored.isExpired(at: now()) ? .expired : .ended)
        signInRow = session.stored.id
        update(evenUnsaved: true) { $0.isCleanupDue = true }
        if let id = session.stored.id { removeCookie(of: id) }
        await tearDown { await self.wipe(client: session.client) }
    }

    // MARK: - Helpers

    private func makeClient(_ login: StoredSession) -> APIClient {
        let held = routeHolds[.init(server: login.server, username: login.username), default: .init(initialState: .init())]
        routeHolds[.init(server: login.server, username: login.username)] = held
        return APIClient(server: login.server, cookie: login.cookie, configuration: configuration, cache: cache, held: held)
    }

    /// For a probe, a try or a sign-out: it leaves nothing behind and does not touch the open archive's cache.
    private func makePassingClient(_ server: ServerAddress, cookie: String? = nil) -> APIClient {
        APIClient(server: server, cookie: cookie, configuration: configuration, cache: URLCache(memoryCapacity: 0, diskCapacity: 0))
    }

    /// Asks the server of a saved login to end its session. True when none is left there.
    private func logout(_ login: StoredSession) async -> Bool {
        guard login.cookie != nil, !login.isExpired(at: now()) else { return true }
        // Not the session's own client, which the wipe ends.
        let client = makePassingClient(login.server, cookie: login.cookie)
        defer { client.urlSession.finishTasksAndInvalidate() }
        return await logout(using: client)
    }

    /// `POST /api/logout` with a 5 s timeout. True only when the server says that the session is over: `success`, or a
    /// 401 for a session that it no longer knows.
    private func logout(using client: APIClient) async -> Bool {
        do {
            let answer: (value: LoginResponse, setCookie: HTTPCookie?) = try await client.post(.logout, body: [String: String]())
            return answer.value.success == true
        } catch {
            return error == .unauthorized
        }
    }

    private func stopWork() async {
        rechecking?.cancel()
        PlayerFactory.stopAll()
        for step in stopSteps { await step() }
    }

    /// The native form of the server's `Clear-Site-Data: "cache"`, plus everything else the archive left. While a file stays,
    /// the cleanup stays due, and the next opening or launch goes on with it.
    private func wipe(client: APIClient?) async {
        // Before the client ends: a download it cancels would give its turn to one that waits.
        await stopWork()
        // Never `invalidateAndCancel()` here: views still holding this client would crash on their next request.
        await client?.endAndWait()
        cache.removeAllCachedResponses()
        for step in wipeSteps {
            await step()
        }
        if await files.clear() { update { $0.isCleanupDue = false } }
    }

    /// Writes a change of the list. When the settings did not take it nothing changed here, unless the change has to hold for
    /// this run all the same.
    @discardableResult
    private func update(evenUnsaved: Bool = false, _ change: (inout ArchiveList) -> Void) -> ArchiveList.Written {
        // What the settings hold can be newer than what is here, so nothing is written over it unread.
        guard readListAgain() else { return .unsure }
        var next = list
        change(&next)
        if next == list, ArchiveList.read(from: defaults) == .list(list) { return .yes }
        let written = next.write(to: defaults, hadList: wasWritten)
        if written == .no { Self.log.error("the list of archives was not saved") } else { wasWritten = true }
        if written == .yes { defaults.set(Keys.hasList, forKey: Keys.currentLogin) }
        isUnsure = written == .unsure
        if written == .yes || evenUnsaved { list = next }
        return written
    }

    /// One that stays is deleted at the next launch, because the list does not name it.
    @discardableResult
    private func deleteRecord(_ id: String) -> Bool {
        do {
            try vault.delete(id)
            return true
        } catch {
            Self.log.error("keychain delete failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// The session is over, so its cookie goes. The rest of the record stays for the row and for the next sign-in. Noted
    /// first: when the Keychain refuses, or the app is closed before it, each launch tries again and none uses the cookie.
    /// An open server has no cookie to miss, so there the note itself stays.
    private func removeCookie(of id: String) {
        update(evenUnsaved: true) { if !$0.dead.contains(id) { $0.dead.append(id) } }
        if var login = rows[id]?.login {
            login.cookie = nil
            rows[id] = SavedArchive(id: id, record: login)
        }
        do {
            var record = try vault.load(id)
            if record?.cookie != nil {
                record?.cookie = nil
                rows[id] = SavedArchive(id: id, record: record)
                if let record { try vault.save(record, as: id) }
            }
            if record?.role != .anonymous { update { $0.dead.removeAll { $0 == id } } }
        } catch {
            Self.log.error("keychain write failed: \(String(describing: error), privacy: .public)")
        }
    }
}
