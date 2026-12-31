import SwiftUI
import Testing
import UIKit
@testable import TGArchive

/// The questions before a sign-out, and the screens around them.
@Suite("Sign-out questions")
@MainActor
struct SignOutQuestionTests {
    private let home = ArchiveServer(), work = ArchiveServer()

    /// The question as iOS shows it.
    private func alert(on screen: HostedScreen) async throws -> UIAlertController {
        #expect(await screen.wait { $0.window.rootViewController?.presentedViewController is UIAlertController }, "no question")
        return try #require(screen.window.rootViewController?.presentedViewController as? UIAlertController)
    }

    private func question(about id: String, in store: SessionStore) async throws -> UIAlertController {
        let screen = try HostedScreen(Text(verbatim: "Row")
            .signOutQuestion(about: store.archive(id), name: "ana", isPresented: .constant(true)).environment(store))
        return try await alert(on: screen)
    }

    @Test("Each question is an alert with a Cancel to see, and none of its words in the grey of an alert's message")
    func cancel() async throws {
        let store = await Phone([home.saved("ana"), work.saved("ben")]).launch()
        let one = try await question(about: "id-0", in: store)
        let screen = try HostedScreen(SignOutOfAllButton().environment(store))
        let title = String(localized: "archives.signOutOfAll")
        #expect(await screen.wait { $0.element(title) != nil })
        _ = screen.element(title)?.accessibilityActivate()
        for alert in [one, try await alert(on: screen)] {
            #expect(alert.preferredStyle == .alert)
            #expect((alert.message ?? "").isEmpty && alert.title?.contains("\n\nArchive TG asks") == true, "\(alert.title ?? "")")
            #expect(alert.actions.contains { $0.style == .cancel && $0.title == String(localized: "common.cancel") })
            #expect(alert.actions.contains { $0.style == .destructive })
        }
    }

    @Test("Only the last archive's question says that the address stays to fill in", arguments: [StoredSession.Role.viewer, .anonymous])
    func whatStays(role: StoredSession.Role) async throws {
        let key: String.LocalizationValue = role == .anonymous ? "settings.disconnect.confirm.message" : "settings.signOut.confirm.message"
        let promise = String(localized: key)
        let home = ArchiveServer(isOpen: role == .anonymous)
        let alone = await Phone([home.saved("ana", role: role)]).launch()
        #expect(try await question(about: "id-0", in: alone).title?.hasSuffix("?\n\n" + promise) == true)
        let two = await Phone([home.saved("ana", role: role), work.saved("ben")]).launch()
        let message = try #require(try await question(about: "id-0", in: two).title)
        #expect(!message.contains("next time"), "\(message)")
        #expect(message.contains("Files you saved elsewhere") && message.contains(String(localized: "archives.signOut.othersStay")))
    }

    @Test("An iPhone's Settings end above the tab bar", .enabled(if: UIDevice.current.userInterfaceIdiom == .phone))
    func settingsAboveTheTabs() async throws {
        let store = await Phone([home.saved("ana"), work.saved("ben")]).launch()
        let session = try #require(store.open)
        let screen = try HostedScreen(TabView {
            Tab("tab.settings", systemImage: "gearshape") { SettingsView(session: session) }
            Tab("tab.chats", systemImage: "gearshape") { Text(verbatim: "Chats") }
        }.environment(store))
        func gap() -> CGFloat? {
            guard let bar = screen.views(UITabBar.self).first, let form = screen.views(UICollectionView.self).first else { return nil }
            return bar.convert(bar.bounds, to: nil).minY - form.convert(form.bounds, to: nil).maxY
        }
        #expect(await screen.waitUntilItStays { _ in gap().map { $0 >= 0 } ?? false }, "the form goes \(-(gap() ?? 0)) points under the tab bar")
    }

    // MARK: - The sign-in screen

    private func words(on server: ServerAddress, reason: EndReason? = nil, row: SavedArchive? = nil) async throws -> [String] {
        let store = FakeArchive.store(vault: MemoryVault())
        await store.restore()
        let screen = try HostedScreen(SignInView(server: server, prefilledToken: nil, reason: reason, row: row, username: nil, onChangeServer: {})
            .environment(store))
        #expect(await screen.wait { $0.element(String(localized: "signin.submit")) != nil })
        return screen.elements.flatMap { [$0.accessibilityLabel, $0.accessibilityValue].compactMap(\.self) }
    }

    @Test("After a session that ended, only a share link's sign-in speaks of a link")
    func reasons() async throws {
        for (role, speaksOfALink) in [(StoredSession.Role.master, false), (.viewer, false), (.anonymous, false), (.token, true)] {
            let row = SavedArchive(id: "a", record: home.saved("ana", role: role))
            let notice = try #require(try await words(on: home.address, reason: .ended, row: row)
                .first { $0.contains("session on this server") || $0.contains("without a login") }, "no reason for \(role)")
            #expect(notice.contains("link") == speaksOfALink, "\(role): \(notice)")
        }
    }

    @Test("Sign In shows http:// and says that nothing is encrypted there, and neither for https",
          arguments: [("http://archive.local:8000", true), ("https://archive.example.com", false)])
    func plainHTTP(address: String, isPlain: Bool) async throws {
        let words = try await words(on: try #require(ServerAddress.parse(address)).address)
        #expect(words.contains { $0.contains(isPlain ? address : "archive.example.com") }, "\(words)")
        #expect(words.contains { $0.contains("not encrypted") } == isPlain)
        #expect(words.contains { $0.contains("http://") } == isPlain)
    }
}
