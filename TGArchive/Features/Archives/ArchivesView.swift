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
            // One title: with the bar's own over the one in the form, the page named itself twice.
            .navigationTitle(titleIsInForm ? Text(verbatim: "") : Text("archives.title"))
            .navigationBarTitleDisplayMode(titleIsInForm ? .inline : .automatic)
            .accessibilityIdentifier("archives.list")
        }
    }
}

/// The list over the Chats screen, to switch in two taps.
struct ArchiveSwitcher: View {
    /// The free width of the bar.
    let room: CGFloat
    @Environment(SessionStore.self) private var store
    @State private var isPresented = false
    /// What the user chose. It runs once the sheet has gone: the add flow cannot come up over it.
    @State private var choice: Choice?

    private enum Choice { case open(String), add }

    var body: some View {
        if let id = store.openArchive, let text = ArchiveText.all(store.archives)[id] {
            Button { isPresented = true } label: {
                NoWider(width: room) { SwitcherLabel(text: text) }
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

/// Offers its content no more than `width`, also when the bar asks for the ideal width. That one is the least that a name
/// can be read in, so it cut every name to a few letters. The button stays as narrow as its words.
private struct NoWider: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: min(proposal.width ?? width, width), height: proposal.height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The words on that button. What tells two with one name apart stays whole while the name keeps room to be read. A longer
/// one is cut, and left out where little of it would show: the list has it in full.
struct SwitcherLabel: View {
    let text: ArchiveText
    /// The least that a cut name or a cut mark can be read in.
    private let least: CGFloat = 60

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // The ideal width is what decides: the least for the part that may be cut, and all of the other one.
            row(mark: text.mark, leadIdeal: least, markIdeal: nil)
            row(mark: text.mark, leadIdeal: nil, markIdeal: least)
            row(mark: nil, leadIdeal: nil, markIdeal: nil)
        }
        .lineLimit(1)
        .font(.subheadline.weight(.semibold))
    }

    private func row(mark: String?, leadIdeal: CGFloat?, markIdeal: CGFloat?) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: text.lead)
                .truncationMode(.middle)
                .frame(idealWidth: leadIdeal)
                .layoutPriority(markIdeal == nil ? 0 : 1)
            if let mark {
                Text(verbatim: mark)
                    .truncationMode(.middle)
                    .frame(idealWidth: markIdeal)
                    .layoutPriority(markIdeal == nil ? 1 : 0)
            }
            Image(systemName: "chevron.up.chevron.down")
                .imageScale(.small)
                .layoutPriority(2)
        }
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
