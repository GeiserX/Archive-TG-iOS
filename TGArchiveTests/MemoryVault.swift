import Foundation
import Synchronization
@testable import TGArchive

/// The Keychain's stand-in: the records in memory. It refuses what a test tells it to, for every record or for one.
final class MemoryVault: SessionVault {
    struct Refused: Error {}
    enum Call: Hashable { case names, load, save, delete }
    enum Moment { case before, after }

    private struct State {
        var records: [String: StoredSession] = [:]
        var refused: Set<Call> = []
        var refusedFor: [String: Set<Call>] = [:]
        var onSave: (@Sendable (Moment) -> Void)?
        var onChange: (@Sendable () -> Void)?
    }

    private let state: Mutex<State>

    /// Starts with the record of a version that kept one login.
    init(_ session: StoredSession? = nil) {
        state = Mutex(State(records: session.map { [oldRecordName: $0] } ?? [:]))
    }

    init(records: [String: StoredSession]) { state = Mutex(State(records: records)) }

    var records: [String: StoredSession] { state.withLock { $0.records } }
    /// The only record, or the newest.
    var stored: StoredSession? { records.values.max { ($0.added ?? .distantPast) < ($1.added ?? .distantPast) } }

    /// Refuses these calls, for one record or for all of them, until the next word about it.
    func refuse(_ calls: Set<Call>, for name: String? = nil) {
        state.withLock { if let name { $0.refusedFor[name] = calls } else { $0.refused = calls } }
    }

    /// Runs around each save.
    func onSave(_ step: (@Sendable (Moment) -> Void)?) { state.withLock { $0.onSave = step } }
    /// Runs after each write that worked.
    func onChange(_ step: (@Sendable () -> Void)?) { state.withLock { $0.onChange = step } }

    private func check(_ call: Call, _ name: String? = nil) throws {
        try state.withLock {
            if $0.refused.contains(call) || name.map({ [refusedFor = $0.refusedFor] in refusedFor[$0]?.contains(call) == true }) == true { throw Refused() }
        }
    }

    func names() throws -> [String] {
        try check(.names)
        return records.keys.sorted()
    }

    func load(_ name: String) throws -> StoredSession? {
        try check(.load, name)
        return records[name]
    }

    func save(_ session: StoredSession, as name: String) throws {
        let onSave = state.withLock { $0.onSave }
        onSave?(.before)
        try check(.save, name)
        state.withLock { $0.records[name] = session }
        onSave?(.after)
        state.withLock { $0.onChange }?()
    }

    func delete(_ name: String) throws {
        try check(.delete, name)
        state.withLock { $0.records[name] = nil }
        state.withLock { $0.onChange }?()
    }

    /// What a version that kept one login has stored.
    func save(_ session: StoredSession) throws { try save(session, as: oldRecordName) }
}

extension SessionStore {
    /// The account name remembered for the server remembered with it.
    var lastUsername: String? { lastServer.flatMap { ServerAddress.parse($0)?.address }.flatMap(lastUsername) }
    /// The only server that did not confirm the last sign-out.
    var signOutUnconfirmedAt: ServerAddress? { signOutUnconfirmed.count == 1 ? signOutUnconfirmed[0].server : nil }
}
