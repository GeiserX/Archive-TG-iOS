import Foundation
import Observation

/// Settings' state: the archive figures, and the sign-out and clear-cache actions.
@MainActor @Observable
final class SettingsModel {
    private(set) var stats: ArchiveStats?
    private(set) var error: APIError?
    private(set) var isSigningOut = false
    /// Set after Clear cache, so the row can say it is done.
    private(set) var cacheCleared = false

    /// `GET /api/stats`. A 401 means the session ended on the server; anything else is a banner.
    func load(_ session: Session, store: SessionStore) async {
        do {
            let stats: ArchiveStats = try await session.client.get(.stats)
            self.stats = stats
            error = nil
        } catch {
            if error == .unauthorized {
                await store.sessionEnded(session.client)
            } else if !error.isCancellation {
                self.error = error
            }
        }
    }

    /// The Archive section shows only when the server's owner allows it.
    var visibleStats: ArchiveStats? {
        guard let stats, stats.showStats == true else { return nil }
        return stats
    }

    /// Exit Demo, or the end of the archive that the question named, also when another one is open by now.
    func signOut(_ session: Session, using store: SessionStore) async {
        guard !isSigningOut else { return }
        isSigningOut = true
        defer { isSigningOut = false }
        if let id = session.stored.id, !session.isDemo { await store.signOut(id) } else { await store.signOut() }
    }

    /// Drops the media, thumbnails, decoded images and downloaded files kept on the device. They download
    /// again, and the session stays.
    func clearCache(_ session: Session, store: SessionStore) async {
        session.client.cache.removeAllCachedResponses()
        await MediaLoader.current(for: session, in: store).purge()
        await store.files.clear()
        cacheCleared = true
    }

    // MARK: - Labels

    /// Only what is true: with downloads off nothing comes back, and the demo's files never came from a server.
    static func clearCacheFooter(for session: Session) -> String {
        session.stored.noDownload || session.isDemo
            ? String(localized: "settings.clearCache.footer.kept") : String(localized: "settings.clearCache.footer")
    }

    /// "Owner", "Viewer", "Share link “Hike photos”" or "Open server".
    nonisolated static func roleLabel(for stored: StoredSession) -> String {
        switch stored.role {
        case .master: String(localized: "settings.role.master")
        case .viewer: String(localized: "settings.role.viewer")
        case .anonymous: String(localized: "settings.role.anonymous")
        case .token:
            if let name = stored.linkLabel {
                String(localized: "settings.role.token.named \(name)")
            } else {
                String(localized: "settings.role.token")
            }
        }
    }
}
