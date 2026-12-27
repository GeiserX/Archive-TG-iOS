import AVFoundation
import Foundation
import Network
import Synchronization
import Testing
@testable import TGArchive

/// A real server on this device. Redirects and cookies follow the system's own rules here, which no stand-in shows.
final class LoopbackServer: Sendable {
    struct Request: Sendable {
        let method: String
        let path: String
        let headers: [String: String]
        var cookie: String? { headers["cookie"] }
    }

    struct Answer: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
        static func redirect(_ url: String, status: Int = 302) -> Answer { Answer(status: status, headers: ["Location": url]) }
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "tgarchive.tests.loopback")
    private final class Heard: Sendable { let list = Mutex<[Request]>([]) }
    private let heard = Heard()
    let port: UInt16
    var requests: [Request] { heard.list.withLock { $0 } }

    init(_ answer: @escaping @Sendable (Request) -> Answer) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let heard = heard
        let queue = queue
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            Self.read(connection, Data()) { request in
                heard.list.withLock { $0.append(request) }
                return answer(request)
            }
        }
        port = try await withCheckedThrowingContinuation { continuation in
            final class Once: Sendable { let isDone = Mutex(false) }
            let once = Once()
            listener.stateUpdateHandler = { new in
                let result: Result<UInt16, any Error>? = switch new {
                case .ready: .success(listener.port?.rawValue ?? 0)
                case let .failed(error): .failure(error)
                default: nil
                }
                guard let result, once.isDone.withLock({ let was = $0; $0 = true; return !was }) else { return }
                continuation.resume(with: result)
            }
            listener.start(queue: queue)
        }
    }

    deinit { listener.cancel() }

    func client(host: String = "127.0.0.1", prefix: String = "", cookie: String? = "secret") -> APIClient {
        APIClient(server: ServerAddress.parse("http://\(host):\(port)\(prefix)")!.address, cookie: cookie,
                  configuration: .ephemeral, cache: MockServer.cache())
    }

    /// One request per connection.
    private static func read(_ connection: NWConnection, _ data: Data, _ answer: @escaping @Sendable (Request) -> Answer) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { chunk, _, isComplete, error in
            let data = data + (chunk ?? Data())
            guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
                if isComplete || error != nil { connection.cancel() } else { read(connection, data, answer) }
                return
            }
            let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2 { headers[parts[0].lowercased()] = parts[1] }
            }
            if data.count - end.upperBound < Int(headers["content-length"] ?? "") ?? 0 {
                return read(connection, data, answer)
            }
            let first = lines[0].split(separator: " ")
            var reply = answer(Request(method: String(first[0]), path: String(first[1]), headers: headers))
            // The player asks for parts of a file.
            if reply.status == 200, let range = headers["range"]?.replacingOccurrences(of: "bytes=", with: "") {
                let ends = range.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
                let from = min(ends[0] ?? 0, reply.body.count), to = min(ends.last.flatMap { $0 } ?? .max, reply.body.count - 1)
                reply.headers["Content-Range"] = "bytes \(from)-\(to)/\(reply.body.count)"
                reply.status = 206
                reply.body = from <= to ? reply.body.subdata(in: from..<to + 1) : Data()
            }
            var head = "HTTP/1.1 \(reply.status) X\r\nContent-Length: \(reply.body.count)\r\nConnection: close\r\nAccept-Ranges: bytes\r\n"
            for (name, value) in reply.headers { head += "\(name): \(value)\r\n" }
            connection.send(content: Data((head + "\r\n").utf8) + reply.body, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}

/// R17: a login goes only to its own archive.
@MainActor
@Suite("The app sends the login only to its own archive")
struct LoginScopeTests {
    enum Target: String, CaseIterable { case samePlace, otherPort, otherHost, otherPath, pathThatBeginsTheSame, pathWithDots }

    /// The archive at `/archive` that sends the first request on, and what the target then hears.
    private func redirected(to target: Target, status: Int = 302, answer: LoopbackServer.Answer = .init(body: Data("{}".utf8)),
                            ask: (LoopbackServer) async -> Void) async throws -> [LoopbackServer.Request] {
        let other = try await LoopbackServer { _ in answer }
        let own = Mutex(UInt16(0))
        let archive = try await LoopbackServer { request in
            guard request.path.contains("/start") || request.path.hasPrefix("/archive/api/login") else { return answer }
            let port = own.withLock { $0 }
            let place = switch target {
            case .samePlace: "http://127.0.0.1:\(port)/archive/target"
            case .otherPort: "http://127.0.0.1:\(other.port)/archive/target"
            case .otherHost: "http://localhost:\(port)/archive/target"
            case .otherPath: "http://127.0.0.1:\(port)/other/target"
            case .pathThatBeginsTheSame: "http://127.0.0.1:\(port)/archive2/target"
            case .pathWithDots: "http://127.0.0.1:\(port)/archive/%2e%2e/other/target"
            }
            return .redirect(place, status: status)
        }
        own.withLock { $0 = archive.port }
        await ask(archive)
        return (archive.requests + other.requests).filter { $0.path.contains("target") }
    }

    @Test("R17: a redirect keeps the login inside the archive's address and nowhere else", arguments: Target.allCases)
    func redirect(target: Target) async throws {
        let heard = try await redirected(to: target) { archive in
            _ = try? await archive.client(prefix: "/archive").data(for: Endpoint.media(ref: "start", key: "1"))
        }
        #expect(!heard.isEmpty, "the redirect was not followed")
        #expect(heard.allSatisfy { ($0.cookie == "viewer_auth=secret") == (target == .samePlace) }, "\(heard)")
        #expect(target == .samePlace || heard.allSatisfy { $0.cookie == nil })
    }

    @Test("R17: a password is never passed on to another address", arguments: Target.allCases, [307, 308])
    func passwordRedirect(target: Target, status: Int) async throws {
        let heard = try await redirected(to: target, status: status) { archive in
            _ = try? await archive.client(prefix: "/archive", cookie: nil).post(.login, body: ["password": "x"]) as (value: AuthCheck, setCookie: HTTPCookie?)
        }
        #expect(heard.count == (target == .samePlace ? 1 : 0), "\(heard)")
    }

    /// Not for a path with escaped dots: the system follows the player's redirects itself.
    @Test("R17: the player sends the login to its own archive only", arguments: Target.allCases.filter { $0 != .pathWithDots })
    func player(target: Target) async throws {
        let sound = try Data(contentsOf: voiceNoteFixture())
        let answer = LoopbackServer.Answer(headers: ["Content-Type": "audio/ogg"], body: sound)
        let heard = try await redirected(to: target, answer: answer) { archive in
            let client = archive.client(prefix: "/archive")
            _ = await PlayerFactory.readiness(of: PlayerFactory.asset(for: .media(ref: "start", key: "1.ogg"), client: client))
            #expect(archive.requests.first?.cookie == "viewer_auth=secret", "the archive itself does not get it")
        }
        #expect(!heard.isEmpty, "the redirect was not followed")
        #expect(heard.allSatisfy { ($0.cookie != nil) == (target == .samePlace) }, "\(heard)")
    }

    @Test("R17: a server that sends http on to https keeps its login; https never goes back to http", arguments: [
        ("http://a.example/tg", "https://a.example/tg/media/1", true),
        ("http://a.example:8000/tg", "https://A.example/tg/media/1", true),
        ("https://a.example/tg", "https://a.example:443/tg", true),
        ("https://a.example/tg", "http://a.example/tg/media/1", false),
        ("http://a.example/tg", "https://a.example/other", false),
        ("http://a.example/tg", "https://b.example/tg/media/1", false),
        ("https://a.example", "https://a.example/anything", true),
        ("https://a.example", "https://a.example.evil.example/anything", false),
        ("https://a.example", "https://a.example:8443/anything", false),
    ])
    func upgrade(archive: String, url: String, isOwn: Bool) throws {
        #expect(try #require(ServerAddress.parse(archive)).address.holds(try #require(URL(string: url))) == isOwn)
    }
}
