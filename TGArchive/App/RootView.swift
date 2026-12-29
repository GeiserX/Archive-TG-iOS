import SwiftUI

/// Picks the screen for the session phase: connect, sign in, or the archive. It owns the one `SessionStore`
/// and hands it to every screen through the environment.
struct RootView: View {
    @State private var store: SessionStore
    /// The user tapped "Other server" on the sign-in screen.
    @State private var changingServer = false
    @Environment(\.scenePhase) private var scenePhase

    init(store: SessionStore = SessionStore()) { _store = State(initialValue: store) }

    var body: some View {
        content
            .environment(store)
            .task { await store.restore() }
            .onChange(of: store.phase) { changingServer = false }
            .onChange(of: scenePhase) { if scenePhase == .active { store.returnToFront() } }
            .fullScreenCover(isPresented: Binding { store.adding != nil } set: { if !$0 { store.cancelAdding() } }) {
                AddArchiveView()
                    .environment(store)
            }
            .alert(problemTitle, isPresented: Binding { store.problem != nil } set: { if !$0 { store.problem = nil } },
                   presenting: store.problem) { _ in
                Button("chat.unavailable.ok") {}
            } message: { problem in
                switch problem {
                case .unreadable: Text("archives.unreadable.message")
                case .notSignedOut: Text("archives.signOutOfAll.failed.message")
                }
            }
    }

    private var problemTitle: Text {
        store.problem == .notSignedOut ? Text("archives.signOutOfAll.failed.title") : Text("archives.unreadable.title")
    }

    @ViewBuilder private var content: some View {
        switch store.phase {
        case .restoring:
            ProgressView()
                .accessibilityIdentifier("root.restoring")
        case .connect:
            ConnectView(initialAddress: store.lastServer ?? "")
        case .archives:
            ArchivesView()
        case let .signIn(server, prefilledToken, reason):
            if changingServer {
                ConnectView(initialAddress: server.baseURL.absoluteString,
                            onCancel: { changingServer = false },
                            onConnected: { changingServer = false })
            } else {
                SignInView(server: server, prefilledToken: prefilledToken, reason: reason, row: store.phaseArchive,
                           username: store.lastUsername(on: server), onChangeServer: {
                               store.changeServer()
                               changingServer = true
                           })
                    .id(SignInIdentity(server: server, token: prefilledToken, reason: reason, row: store.phaseArchive?.id))
            }
        case let .ready(session):
            MainTabView(session: session)
                .id(session.opening)
        }
    }
}

/// A new server, link, reason or saved archive starts the sign-in screen afresh.
struct SignInIdentity: Hashable {
    let server: ServerAddress
    let token: String?
    let reason: EndReason?
    let row: String?
}

#Preview {
    RootView()
}
