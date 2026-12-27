import SwiftUI

/// The saved archives while none is open: after a sign-out, and at a launch after one.
struct ArchivesView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// As in Settings: on a wide iPad the bar's large title stands far from the card.
    private var titleIsInForm: Bool { DeviceLayout.isPad && sizeClass == .regular }

    var body: some View {
        NavigationStack {
            Form {
                if titleIsInForm {
                    Section {
                        Text("archives.title")
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                SignOutNotice()
                Section {
                    ArchiveRows(archives: store.archives) { archive in
                        Task { @MainActor in await store.open(archive.id) }
                    }
                    AddArchiveButton { store.startAdding() }
                } header: {
                    Text("archives.none")
                        .textCase(nil)
                }
                Section { SignOutOfAllButton() }
            }
            .readableContentWidth()
            .navigationTitle(Text("archives.title"))
            .navigationBarTitleDisplayMode(titleIsInForm ? .inline : .automatic)
            .accessibilityIdentifier("archives.list")
        }
    }
}

/// The list over the Chats screen, to switch in two taps.
struct ArchiveSwitcher: View {
    @Environment(SessionStore.self) private var store
    @State private var isPresented = false
    /// What the user chose. It runs once the sheet has gone: the add flow cannot come up over it.
    @State private var choice: Choice?
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 170

    private enum Choice { case open(String), add }

    var body: some View {
        if let id = store.openArchive, let text = ArchiveText.all(store.archives)[id] {
            Button { isPresented = true } label: {
                SwitcherLabel(text: text)
                    .frame(maxWidth: min(width, 240))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("archives.switch.open \(text.short)"))
            .accessibilityIdentifier("archives.switch")
            .accessibilityShowsLargeContentViewer { Text(verbatim: text.short) }
            .sheet(isPresented: $isPresented, onDismiss: run) { sheet }
        }
    }

    private var sheet: some View {
        NavigationStack {
            Form {
                Section {
                    ArchiveRows(archives: store.archives) { choose(.open($0.id)) }
                    AddArchiveButton { choose(.add) }
                }
            }
            .navigationTitle(Text("archives.switch"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { isPresented = false }
                        .accessibilityIdentifier("archives.switch.cancel")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func choose(_ choice: Choice) {
        self.choice = choice
        isPresented = false
    }

    private func run() {
        defer { choice = nil }
        switch choice {
        case let .open(id): Task { @MainActor in await store.open(id) }
        case .add: store.startAdding()
        case nil: break
        }
    }
}

/// The words on that button. Where the room ends, the name gives way and not what tells two with one name apart.
struct SwitcherLabel: View {
    let text: ArchiveText

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: text.lead)
                .truncationMode(.middle)
            if let mark = text.mark {
                Text(verbatim: mark)
                    .truncationMode(.middle)
                    .layoutPriority(1)
            }
            Image(systemName: "chevron.up.chevron.down")
                .imageScale(.small)
                .layoutPriority(2)
        }
        .lineLimit(1)
        .font(.subheadline.weight(.semibold))
    }
}

/// "Add Archive": today's connect and sign-in screens, over the archive that is open.
struct AddArchiveView: View {
    @Environment(SessionStore.self) private var store
    /// Kept while the flow closes, so that its last screen does not go blank on the way.
    @State private var step: SessionStore.AddStep = .connect

    var body: some View {
        Group {
            switch step {
            case .connect:
                ConnectView(isAdding: true, onCancel: { store.cancelAdding() })
            case let .signIn(server, token, reason, row):
                SignInView(server: server, prefilledToken: token, reason: reason, row: row.flatMap(store.archive),
                           username: nil, onCancel: { store.cancelAdding() }, onChangeServer: { store.changeServerToAdd() })
                    .id(SignInIdentity(server: server, token: token, reason: reason, row: row))
            }
        }
        .onChange(of: store.adding, initial: true) { _, adding in
            if let adding { step = adding }
        }
    }
}
