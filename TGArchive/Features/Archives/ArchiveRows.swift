import SwiftUI

/// The saved archives as rows of a form: a tap opens one, a swipe or VoiceOver's action signs it out. Settings,
/// the list and the sign-in and connect screens share them.
struct ArchiveRows: View {
    var archives: [SavedArchive]
    let pick: (SavedArchive) -> Void

    @Environment(SessionStore.self) private var store

    var body: some View {
        let texts = ArchiveText.all(store.archives)
        ForEach(archives) { archive in
            if let text = texts[archive.id] { ArchiveRow(archive: archive, text: text) { pick(archive) } }
        }
    }
}

private struct ArchiveRow: View {
    let archive: SavedArchive
    let text: ArchiveText
    let pick: () -> Void

    @Environment(SessionStore.self) private var store
    @State private var asksToSignOut = false
    @Environment(\.scenePhase) private var scenePhase
    /// Counts the looks at the clock: each one draws the row again, with the date of that moment.
    @State private var looks = 0

    private var isOpen: Bool { store.openArchive == archive.id }
    private var needsSignIn: Bool { archive.needsSignIn(at: store.now()) }

    var body: some View {
        let needsSignIn = looks >= 0 && self.needsSignIn
        Button(action: pick) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: text.title)
                        .foregroundStyle(.primary)
                    Group {
                        Text(verbatim: text.detail)
                        if let extra = text.extra { Text(verbatim: extra) }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    if needsSignIn {
                        Label("archives.state.signInAgain", systemImage: "exclamationmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(.tint)
                    }
                }
                Spacer(minLength: 0)
                if isOpen {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        // Without it a form tints all words of a button.
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text.lines.joined(separator: ", ")))
        .accessibilityValue(state)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("archive.row")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Not a destructive role: the row would leave before the question is answered.
            Button(signOutTitle) { asksToSignOut = true }
                .tint(.red)
                .accessibilityIdentifier("archive.signOut")
                // The list makes a VoiceOver action of each swipe, and SwiftUI adds the same one to the row. One is enough.
                .accessibilityHidden(true)
        }
        .signOutQuestion(about: archive, name: text.name, isPresented: $asksToSignOut)
        // The date can come while the row shows, and the clock of the device can be set, to a later or an earlier time.
        .task(id: Look(archive: archive, number: looks)) {
            guard !needsSignIn, let end = archive.login?.cookieExpires else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSince(store.now())))
            if !Task.isCancelled { looks += 1 }
        }
        .onAppear { looks += 1 }
        .onChange(of: scenePhase) { looks += 1 }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSSystemClockDidChange).map({ _ in true }) { looks += 1 }
        }
    }

    private struct Look: Equatable {
        let archive: SavedArchive
        let number: Int
    }

    private var state: Text {
        if needsSignIn { return Text("archives.state.signInAgain") }
        return isOpen ? Text("archives.state.open") : Text(verbatim: "")
    }

    private var signOutTitle: LocalizedStringKey { archive.isOpenServer ? "settings.disconnect" : "settings.signOut" }
}

extension View {
    /// Asks before `archive` is signed out, naming it.
    func signOutQuestion(about archive: SavedArchive?, name: String, isPresented: Binding<Bool>) -> some View {
        modifier(SignOutQuestion(archive: archive, name: name, isPresented: isPresented))
    }
}

struct SignOutQuestion: ViewModifier {
    let archive: SavedArchive?
    let name: String
    @Binding var isPresented: Bool
    @Environment(SessionStore.self) private var store

    private var isOpenServer: Bool { archive?.isOpenServer == true }

    func body(content: Content) -> some View {
        // An alert, not a confirmation dialog: that one has no Cancel to see and stands beside its row.
        content.alert(Self.words(title, message), isPresented: $isPresented) {
            Button("common.cancel", role: .cancel) {}
            Button(role: .destructive) {
                guard let archive else { return }
                Task { @MainActor in await store.signOut(archive.id) }
            } label: {
                Text(isOpenServer ? LocalizedStringKey("settings.disconnect") : LocalizedStringKey("settings.signOut"))
            }
            .accessibilityIdentifier("settings.signOut.confirm")
        }
    }

    /// The whole question as the title. iOS draws the message of an alert in a grey below a contrast of 4.5:1, whatever
    /// style it gets, and a title alone in black or white and in normal weight.
    static func words(_ title: String, _ message: String) -> Text {
        Text(verbatim: title + "\n\n" + message)
    }

    private var title: String {
        isOpenServer ? String(localized: "settings.disconnect.confirm.title \(name)") : String(localized: "settings.signOut.confirm.title \(name)")
    }

    private var message: String {
        Self.message(role: archive?.login?.role, isOpen: archive.map { store.openArchive == $0.id } ?? false,
                     othersStay: store.archives.count > 1)
    }

    /// The address and the username stay to fill in next time only when no other archive is left.
    static func message(role: StoredSession.Role?, isOpen: Bool, othersStay: Bool) -> String {
        let what = switch (role, isOpen) {
        case (.anonymous, true) where othersStay: String(localized: "archives.disconnect.message")
        case (.anonymous, true): String(localized: "settings.disconnect.confirm.message")
        case (.anonymous, false): String(localized: "archives.disconnect.row.message")
        case (.token, true): String(localized: "archives.signOut.link.message")
        case (_, true) where othersStay: String(localized: "archives.signOut.link.message")
        case (_, true): String(localized: "settings.signOut.confirm.message")
        case (_, false): String(localized: "archives.signOut.row.message")
        }
        return othersStay ? what + " " + String(localized: "archives.signOut.othersStay") : what
    }
}

/// "Sign Out of All", with its one question. It shows when two or more are saved.
struct SignOutOfAllButton: View {
    @Environment(SessionStore.self) private var store
    @State private var asks = false

    var body: some View {
        if store.archives.count > 1 {
            Button("archives.signOutOfAll", role: .destructive) { asks = true }
                .accessibilityIdentifier("archives.signOutOfAll")
                .alert(SignOutQuestion.words(String(localized: "archives.signOutOfAll.title \(store.archives.count)"),
                                             String(localized: "archives.signOutOfAll.message")), isPresented: $asks) {
                    Button("common.cancel", role: .cancel) {}
                    Button("archives.signOutOfAll", role: .destructive) {
                        Task { @MainActor in await store.signOutOfAll() }
                    }
                    .accessibilityIdentifier("archives.signOutOfAll.confirm")
                }
        }
    }
}

struct AddArchiveButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label("archives.add", systemImage: "plus") }
            .accessibilityIdentifier("archives.add")
    }
}

/// The servers that did not confirm the last sign-out, as a row of its own.
struct SignOutNotice: View {
    @Environment(SessionStore.self) private var store

    var body: some View {
        if let notice = store.signOutNotice {
            Section {
                Label { Text(verbatim: notice) } icon: { Image(systemName: "info.circle") }
                    .accessibilityIdentifier("archives.unconfirmed")
            }
        }
    }
}

/// The other saved archives, on the screens that show while none is open.
struct SavedArchivesSection: View {
    /// The one that the screen is about.
    var except: String?
    @Environment(SessionStore.self) private var store

    var body: some View {
        let others = store.archives.filter { $0.id != except }
        if !others.isEmpty {
            Section {
                ArchiveRows(archives: others) { archive in
                    Task { @MainActor in await store.open(archive.id) }
                }
            } header: {
                Text("archives.title")
            }
        }
    }
}
