import AVFoundation

/// Builds the players for the archive's videos, round videos, voice notes and audio files.
///
/// AVFoundation fetches media with its own HTTP stack, not the session's `URLSession`, so the session cookie
/// goes in through the public `AVURLAssetHTTPCookiesKey`: an `HTTPCookie` built from the stored value for the
/// server's host, port and path, and `Secure` when it is for https. The private header-fields option is
/// never used. The server answers byte ranges, which AVFoundation needs to stream a file.
@MainActor
enum PlayerFactory {
    /// The session cookie in the form AVFoundation takes, one for each port of the archive. None for an anonymous server.
    nonisolated static func cookies(for client: APIClient) -> [HTTPCookie] {
        // Another service on the same host is another server. One that sends http on to https is not.
        let isHTTPS = client.server.isHTTPS, own = client.server.baseURL.port ?? (isHTTPS ? 443 : 80)
        return cookies(for: client, ports: isHTTPS || own == 443 ? [own] : [own, 443])
    }

    /// The system reads only the first port of a cookie, and keeps one cookie for each path. So the second port gets a
    /// path of its own: every file that is played lies under it.
    nonisolated static func cookies(for client: APIClient, ports: [Int]) -> [HTTPCookie] {
        let base = client.server.baseURL.path()
        return zip(ports, [base.nonBlank ?? "/", base + "/media"]).compactMap { cookie(for: client, port: $0, path: $1) }
    }

    nonisolated private static func cookie(for client: APIClient, port: Int, path: String) -> HTTPCookie? {
        guard let value = client.cookie, !value.isEmpty, let host = client.server.baseURL.host(percentEncoded: false) else {
            return nil
        }
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: APIClient.cookieName,
            .value: value,
            .domain: host,
            .path: path,
            .port: "\(port)",
            .version: "1",
        ]
        // Port 443 is there for the server that sends http on to https. An archive whose own address is http on 443 stays http.
        if client.server.isHTTPS || port == 443 && client.server.baseURL.port != 443 { properties[.secure] = "TRUE" }
        return HTTPCookie(properties: properties)
    }

    /// The asset options: the session cookie, when there is one.
    nonisolated static func options(for client: APIClient) -> [String: Any] {
        let cookies = cookies(for: client)
        return cookies.isEmpty ? [:] : [AVURLAssetHTTPCookiesKey: cookies]
    }

    /// The file of a media route as an asset, its URL built under the server's path prefix.
    /// In the demo the file comes from the app bundle: AVFoundation never asks `DemoURLProtocol`. A demo file the
    /// bundle lacks (the demo's clip missing from disk) fails on this device, without a lookup of the demo host.
    static func asset(for endpoint: Endpoint, client: APIClient) -> AVURLAsset {
        let url = endpoint.url(base: client.server.baseURL)
        if url.host() == DemoArchive.address.host {
            return AVURLAsset(url: DemoArchive.shared.fileURL(for: url) ?? URL(filePath: "/dev/null"))
        }
        return AVURLAsset(url: url, options: options(for: client))
    }

    /// A player for a media route. Playback follows the media volume, not the ring/silent switch.
    static func player(for endpoint: Endpoint, client: APIClient) -> AVPlayer {
        player(for: AVPlayerItem(asset: asset(for: endpoint, client: client)))
    }

    /// A player for an item made from one of these assets.
    static func player(for item: AVPlayerItem) -> AVPlayer {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        return watched(AVPlayer(playerItem: item))
    }

    private static let players = NSHashTable<AVPlayer>.weakObjects()

    /// Has `stopAll` stop this player too.
    static func watched<Player: AVPlayer>(_ player: Player) -> Player {
        players.add(player)
        return player
    }

    /// Stops every sound and video, and has each player let go of its file. The session store calls it when an archive is
    /// left: a view that goes away can do it too late.
    static func stopAll() {
        AudioPlayback.stopCurrent()
        for player in players.allObjects {
            player.pause()
            (player as? AVQueuePlayer)?.removeAllItems()
            player.replaceCurrentItem(with: nil)
        }
        players.removeAllObjects()
    }

    /// What AVFoundation makes of a file before it plays.
    enum Readiness: Equatable, Sendable {
        case playable(duration: Double?)
        /// AVFoundation cannot read or decode the file on this device.
        case unsupported
        /// The server answered 401: the session ended.
        case unauthorized
        /// It did not load: offline, refused, or a server error.
        case failed
    }

    /// Loads what playback needs to know. The asset keeps what it loaded, so a player made from the same asset
    /// does not fetch it again.
    nonisolated static func readiness(of asset: AVURLAsset) async -> Readiness {
        do {
            let (playable, duration) = try await asset.load(.isPlayable, .duration)
            guard playable else { return .unsupported }
            let seconds = duration.seconds
            return .playable(duration: seconds.isFinite && seconds > 0 ? seconds : nil)
        } catch {
            return readiness(for: error)
        }
    }

    /// A load error read as a readiness: AVFoundation's own errors mean it cannot play the file (no reader, no
    /// decoder, or damaged), unless a network error lies under them; a 401 reaches AVFoundation as
    /// `userAuthenticationRequired`.
    nonisolated static func readiness(for error: any Error) -> Readiness {
        let error = error as NSError
        if error.domain == NSURLErrorDomain {
            return error.code == URLError.userAuthenticationRequired.rawValue ? .unauthorized : .failed
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSURLErrorDomain {
            return readiness(for: underlying)
        }
        return error.domain == AVFoundationErrorDomain ? .unsupported : .failed
    }
}
