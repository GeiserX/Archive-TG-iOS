import Foundation

/// The words of the saved archives. No two of one list read the same.
struct ArchiveText: Equatable {
    /// The host, with a port that is not the usual one.
    let title: String
    /// The account name and the role, as Settings shows them.
    let detail: String
    /// What tells it from another one with the same words, else nil.
    let extra: String?
    /// One short name for the button on the Chats screen.
    let short: String
    /// How a question names it.
    let name: String

    var lines: [String] { [title, detail, extra].compactMap(\.self) }

    static func all(_ archives: [SavedArchive]) -> [String: ArchiveText] {
        let plain = archives.enumerated().map { Plain($1, place: $0 + 1) }
        return Dictionary(uniqueKeysWithValues: zip(archives, plain).map { archive, text in
            let twins = plain.filter { $0.title == text.title && $0.detail == text.detail }
            let extra = twins.count == 1 ? nil : (1...3).lazy.map { text.extra($0) }.enumerated().first { level, extra in
                level == 2 || twins.count { $0.extra(level + 1) == extra } == 1
            }?.element
            let full = [text.owner, text.title, extra].compactMap(\.self).joined(separator: " · ")
            let short = text.owner ?? text.title
            // The host too when two share the short name, and all of it when that is still not enough.
            let sameShort = plain.filter { ($0.owner ?? $0.title) == short }
            let withHost = [text.owner, text.title].compactMap(\.self).joined(separator: " · ")
            let isEnough = sameShort.count { $0.title == text.title } == 1
            let detailed = ([text.title, text.detail, extra] as [String?]).compactMap(\.self).joined(separator: " · ")
            return (archive.id, ArchiveText(title: text.title, detail: text.detail, extra: extra,
                                            short: sameShort.count == 1 ? short : isEnough ? withHost : detailed,
                                            name: isEnough || sameShort.count == 1 ? full : detailed))
        })
    }

    private struct Plain {
        let title: String
        let detail: String
        /// The account name or the label of the share link.
        let owner: String?
        private let path: String?
        private let added: Date?

        init(_ archive: SavedArchive, place: Int) {
            guard let login = archive.login else {
                // Its number in the list tells it from the next one.
                title = String(localized: "archives.unreadable \(place)")
                detail = String(localized: "archives.unreadable.detail")
                (owner, path, added) = (nil, nil, nil)
                return
            }
            title = login.server.hostAndPort
            detail = [login.accountName, SettingsModel.roleLabel(for: login)].compactMap(\.self).joined(separator: " · ")
            owner = login.accountName ?? login.linkLabel
            path = login.server.baseURL.path().nonBlank
            added = login.added
        }

        /// The path, then the date it was added too, then the time.
        func extra(_ level: Int) -> String? {
            let date = level > 1 ? added.map {
                String(localized: "archives.added \($0.formatted(date: .abbreviated, time: level > 2 ? .standard : .omitted))")
            } : nil
            return [path, date].compactMap(\.self).joined(separator: " · ").nonBlank
        }
    }
}

extension SessionStore {
    /// What to say about the servers that did not confirm the last sign-out.
    var signOutNotice: String? {
        let names = signOutUnconfirmed.map(\.hostAndPort)
        guard let first = names.first else { return nil }
        return names.count == 1 ? String(localized: "archives.unconfirmed.one \(first)")
            : String(localized: "archives.unconfirmed \(names.formatted(.list(type: .and)))")
    }
}
