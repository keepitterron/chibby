import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// What Spotify is playing on this phone, and the rider's playlists, through the Spotify
/// Web API. Sign-in is the authorization-code flow with PKCE, so there is no client secret;
/// the tokens live in the Keychain and are renewed without the rider.
final class Spotify: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding, @unchecked Sendable {
    struct Playing: Equatable {
        var isPlaying: Bool
        var title: String?
        var artist: String?
        var contextUri: String?
    }

    struct Playlist: Equatable, Codable {
        var uri: String
        var name: String
    }

    @Published private(set) var connected = false
    @Published private(set) var lastError: String?

    /// The client ID of the rider's own Spotify developer app, from `SPOTIFY_CLIENT_ID` in
    /// Config/Signing.xcconfig.
    static let clientId = (Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String ?? "")
        .trimmingCharacters(in: .whitespaces)
    static let redirectUri = "chibby://spotify-callback"
    private static let scopes = "user-read-playback-state user-modify-playback-state playlist-read-private playlist-read-collaborative"
    private static let playlistsKey = "spotifyPlaylists"

    var isConfigured: Bool { !Self.clientId.isEmpty }

    /// Called whenever what is playing or the playlists change.
    var onChange: (@Sendable () -> Void)?

    /// Receives what the Web API answered, for the log.
    var onNote: (@Sendable (String) -> Void)?

    private let lock = NSLock()
    private var tokens: Tokens? = Tokens.load()
    private var playingNow: Playing?
    private var playlistsNow: [Playlist] = (UserDefaults.standard.data(forKey: Spotify.playlistsKey))
        .flatMap { try? JSONDecoder().decode([Playlist].self, from: $0) } ?? []
    private var lastPoll = Date.distantPast
    private var polling = false
    private var lastNote = ""
    private var authSession: ASWebAuthenticationSession?

    override init() {
        super.init()
        connected = tokens != nil
    }

    /// What Spotify plays on this phone; `nil` when it is signed out, silent, or playing elsewhere.
    var playing: Playing? { lock.withLock { playingNow } }
    var playlists: [Playlist] { lock.withLock { playlistsNow } }

    // MARK: Sign-in

    func connect() {
        guard isConfigured else { return }
        let verifier = Self.randomString(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            .init(name: "client_id", value: Self.clientId),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirectUri),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "scope", value: Self.scopes),
        ]
        let session = ASWebAuthenticationSession(url: components.url!, callbackURLScheme: "chibby") { [weak self] callback, error in
            guard let self else { return }
            let items = callback.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
            guard let code = items.first(where: { $0.name == "code" })?.value else {
                let reason = items.first(where: { $0.name == "error" })?.value ?? error?.localizedDescription ?? "cancelled"
                self.report("Spotify sign-in: \(reason)")
                return
            }
            Task { await self.exchange(["grant_type": "authorization_code", "code": code,
                                        "redirect_uri": Self.redirectUri, "code_verifier": verifier]) }
        }
        session.presentationContextProvider = self
        authSession = session
        session.start()
    }

    func disconnect() {
        Tokens.delete()
        UserDefaults.standard.removeObject(forKey: Self.playlistsKey)
        lock.withLock {
            tokens = nil
            playingNow = nil
            playlistsNow = []
        }
        DispatchQueue.main.async { self.connected = false }
        onChange?()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    // MARK: Reading

    /// Reads what is playing, at most once every few seconds. Call on every wake.
    func poll(force: Bool = false) {
        let due: Bool = lock.withLock {
            guard tokens != nil, !polling, force || Date().timeIntervalSince(lastPoll) >= 5 else { return false }
            polling = true
            lastPoll = Date()
            return true
        }
        guard due else { return }
        Task {
            await readPlayer()
            lock.withLock { polling = false }
        }
    }

    func refreshPlaylists() {
        Task {
            var found: [Playlist] = []
            var next: String? = "https://api.spotify.com/v1/me/playlists?limit=50"
            while let url = next, found.count < 200 {
                guard let (data, status) = await call("GET", url), status == 200,
                      let page = try? JSONDecoder().decode(PlaylistPage.self, from: data) else {
                    onNote?("Spotify playlists: could not be read")
                    return
                }
                found += page.items.compactMap { $0 }.map { Playlist(uri: $0.uri, name: $0.name) }
                next = page.next
            }
            let changed: Bool = lock.withLock {
                guard playlistsNow != found else { return false }
                playlistsNow = found
                return true
            }
            if let data = try? JSONEncoder().encode(found) { UserDefaults.standard.set(data, forKey: Self.playlistsKey) }
            onNote?("Spotify playlists: \(found.count)")
            if changed { onChange?() }
        }
    }

    // MARK: Playing

    enum Command { case play, pause, next, previous }

    /// Sends a playback command to Spotify's active device. `false` when Spotify did not take it.
    func send(_ command: Command) async -> Bool {
        let (method, path): (String, String)
        switch command {
        case .play: (method, path) = ("PUT", "play")
        case .pause: (method, path) = ("PUT", "pause")
        case .next: (method, path) = ("POST", "next")
        case .previous: (method, path) = ("POST", "previous")
        }
        guard let (_, status) = await call(method, "https://api.spotify.com/v1/me/player/\(path)") else { return false }
        return status < 300
    }

    func play(contextUri: String) {
        Task {
            let body = try? JSONSerialization.data(withJSONObject: ["context_uri": contextUri])
            if let (_, status) = await call("PUT", "https://api.spotify.com/v1/me/player/play", body: body), status >= 300 {
                report(status == 404 ? "Open Spotify on the phone first" : "Spotify refused the playlist (\(status))")
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            await readPlayer()
        }
    }

    // MARK: Internals

    private func readPlayer() async {
        guard let (data, status) = await call("GET", "https://api.spotify.com/v1/me/player") else {
            note("Spotify player: no answer")
            return
        }
        var new: Playing?
        var outcome = "status \(status)"
        if status == 200 {
            do {
                let player = try JSONDecoder().decode(Player.self, from: data)
                outcome = "\(player.is_playing ? "playing" : "paused") on a \(player.device?.type ?? "device")"
                    + (player.item?.name == nil ? ", no track" : "")
                if player.device?.type?.lowercased() == "smartphone" {
                    new = Playing(isPlaying: player.is_playing,
                                  title: player.item?.name,
                                  artist: player.item?.artists?.map(\.name).joined(separator: ", "),
                                  contextUri: player.context?.uri)
                }
            } catch {
                outcome = "unreadable answer: \(error)"
            }
        } else if status == 204 {
            outcome = "nothing playing"
        }
        note("Spotify player: \(outcome)")
        let changed: Bool = lock.withLock {
            guard playingNow != new else { return false }
            playingNow = new
            return true
        }
        if changed { onChange?() }
    }

    /// Notes an outcome for the log, once per distinct text.
    private func note(_ text: String) {
        let fresh: Bool = lock.withLock {
            guard lastNote != text else { return false }
            lastNote = text
            return true
        }
        if fresh { onNote?(text) }
    }

    /// One authorized request; renews the access token first when it is about to run out.
    private func call(_ method: String, _ url: String, body: Data? = nil) async -> (Data, Int)? {
        guard let token = await accessToken(), let target = URL(string: url) else { return nil }
        var request = URLRequest(url: target)
        request.httpMethod = method
        request.timeoutInterval = 8
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return nil }
        return (data, http.statusCode)
    }

    private func accessToken() async -> String? {
        guard let current = lock.withLock({ tokens }) else { return nil }
        if current.expires.timeIntervalSinceNow > 60 { return current.access }
        await exchange(["grant_type": "refresh_token", "refresh_token": current.refresh])
        return lock.withLock { tokens?.access }
    }

    private func exchange(_ fields: [String: String]) async {
        var form = URLComponents()
        form.queryItems = (fields.merging(["client_id": Self.clientId]) { a, _ in a }).map { .init(name: $0.key, value: $0.value) }
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return }   // offline: keep what we have
        guard http.statusCode == 200, let answer = try? JSONDecoder().decode(TokenAnswer.self, from: data) else {
            if http.statusCode == 400 || http.statusCode == 401 {
                report("Spotify sign-in expired. Connect again.")
                disconnect()
            }
            return
        }
        let previous = lock.withLock { tokens?.refresh }
        guard let refresh = answer.refresh_token ?? previous ?? fields["refresh_token"] else { return }
        let new = Tokens(access: answer.access_token, refresh: refresh,
                         expires: Date().addingTimeInterval(Double(answer.expires_in)))
        new.save()
        lock.withLock { tokens = new }
        DispatchQueue.main.async {
            self.connected = true
            self.lastError = nil
        }
        if fields["grant_type"] == "authorization_code" {
            refreshPlaylists()
            poll(force: true)
        }
    }

    private func report(_ text: String) {
        DispatchQueue.main.async { self.lastError = text }
    }

    private static func randomString(_ length: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<length).map { _ in alphabet.randomElement()! })
    }

    // MARK: Wire shapes

    private struct TokenAnswer: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
    }

    private struct Player: Decodable {
        struct Device: Decodable { let type: String? }
        struct Artist: Decodable { let name: String }
        struct Item: Decodable { let name: String?; let artists: [Artist]? }
        struct Context: Decodable { let uri: String? }
        let is_playing: Bool
        let device: Device?
        let item: Item?
        let context: Context?
    }

    private struct PlaylistPage: Decodable {
        struct Item: Decodable { let uri: String; let name: String }
        let items: [Item?]
        let next: String?
    }

    /// The Spotify tokens, as one Keychain item readable after the first unlock so a wake
    /// with the phone locked can renew them.
    private struct Tokens: Codable {
        var access: String
        var refresh: String
        var expires: Date

        private static var query: [String: Any] {
            [kSecClass as String: kSecClassGenericPassword,
             kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "chibby") + ".spotify",
             kSecAttrAccount as String: "tokens"]
        }

        static func load() -> Tokens? {
            var q = query
            q[kSecReturnData as String] = true
            var result: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
            return try? JSONDecoder().decode(Tokens.self, from: data)
        }

        func save() {
            guard let data = try? JSONEncoder().encode(self) else { return }
            Tokens.delete()
            var q = Tokens.query
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }

        static func delete() {
            SecItemDelete(query as CFDictionary)
        }
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
