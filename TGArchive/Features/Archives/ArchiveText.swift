import Foundation

/// The words of the saved archives. No two of one list read the same.
struct ArchiveText: Equatable {
    /// The host, with a port that is not the usual one.
    let title: String
    /// The account name and the role, as Settings shows them.
    let detail: String
    /// What tells it from another one with the same words, else nil.
    let extra: String?
    /// The button on the Chats screen: the account name or the label of the share link, else the host.
    let lead: String
    /// And what tells it from another one with the same lead, as short as it can be: the button has little room.
    let mark: String?
    /// How a question and a notice name it: the words of its row.
    let name: String

    var short: String { [lead, mark].compactMap(\.self).joined(separator: " · ") }
    var lines: [String] { [title, detail, extra].compactMap(\.self) }

    static func all(_ archives: [SavedArchive]) -> [String: ArchiveText] {
        let plain = archives.enumerated().map { Plain($1, place: $0 + 1) }
        return Dictionary(zip(archives, plain).map { archive, text in
            let twins = plain.filter { $0.title == text.title && $0.detail == text.detail }
            let extra = twins.count == 1 ? nil : (1...4).lazy.map { text.extra($0) }.enumerated().first { level, extra in
                level == 3 || twins.count { $0.extra(level + 1) == extra } == 1
            }?.element
            let lead = text.owner ?? text.title
            let sameLead = plain.filter { ($0.owner ?? $0.title) == lead }
            let mark = sameLead.count == 1 ? nil : text.marks.indices.first { mark in
                text.marks[mark] != nil && sameLead.count { $0.marks[mark] == text.marks[mark] } == 1
            }.flatMap { text.marks[$0] } ?? extra
            return (archive.id, ArchiveText(title: text.title, detail: text.detail, extra: extra,
                                            lead: lead, mark: mark == lead ? nil : mark,
                                            name: [text.title, text.detail, extra].compactMap(\.self).joined(separator: " · ")))
        }, uniquingKeysWith: { first, _ in first })
    }

    private struct Plain {
        let title: String
        let detail: String
        /// The account name or the label of the share link.
        let owner: String?
        /// What can tell two with one owner apart: the host, the port, the path, both, the role, all of it.
        let marks: [String?]
        private let path: String?
        private let added: Date?
        private let place: Int

        init(_ archive: SavedArchive, place: Int) {
            self.place = place
            guard let login = archive.login else {
                // Its number in the list tells it from the next one.
                title = String(localized: "archives.unreadable \(place)")
                detail = String(localized: "archives.unreadable.detail")
                (owner, marks, path, added) = (nil, [], nil, nil)
                return
            }
            title = login.server.hostAndPort
            detail = [login.accountName, SettingsModel.roleLabel(for: login)].compactMap(\.self).joined(separator: " · ")
            owner = login.accountName ?? login.linkLabel
            path = login.server.baseURL.path().nonBlank
            added = login.added
            let role = SettingsModel.roleLabel(for: login), address = title + (path ?? "")
            let port = title == login.server.host ? nil : login.server.baseURL.port.map { ":\($0)" }
            marks = [login.server.host, port, path, address, role, [address, role].compactMap(\.self).joined(separator: " · ")]
        }

        /// The path, then the date it was added too, then the time, then its number in the list.
        func extra(_ level: Int) -> String? {
            let date = level > 1 ? added.map {
                String(localized: "archives.added \($0.formatted(date: .abbreviated, time: level > 2 ? .standard : .omitted))")
            } : nil
            let number = level > 3 ? String(localized: "archives.unreadable \(place)") : nil
            return [path, date, number].compactMap(\.self).joined(separator: " · ").nonBlank
        }
    }
}

extension SessionStore {
    /// What to say about the archives whose server did not confirm the last sign-out.
    var signOutNotice: String? {
        let names = signOutUnconfirmed.map(\.name)
        guard let first = names.first else { return nil }
        return names.count == 1 ? String(localized: "archives.unconfirmed.one \(first)")
            : String(localized: "archives.unconfirmed \(names.formatted(.list(type: .and)))")
    }
}
