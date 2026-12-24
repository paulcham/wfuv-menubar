// WFUV Menu Bar: an unofficial menu bar player for WFUV 90.7.
// Streams the station and shows the current artist and song in the menu bar.
// Made by a listener. Not affiliated with WFUV, Fordham University, Spotify or Apple.

import AppKit
import AVFoundation
import CryptoKit
import MediaPlayer
import os
import Security

// MARK: - Settings you might want to change

/// Longest text shown in the menu bar. The dropdown always shows it in full.
let maxMenuBarCharacters = 45

/// The 128 kbps stream WFUV publishes for other players, then the lighter 64 kbps one its website uses.
let streamURLs = [
    URL(string: "https://onair.wfuv.org/onair-hi")!,
    URL(string: "https://onair.wfuv.org/onair-aacplus")!,
]

/// The red from WFUV's logo, used for the menu bar lettering while playing.
let wfuvRed = NSColor(srgbRed: 207 / 255, green: 32 / 255, blue: 55 / 255, alpha: 1)

/// Used for the check mark and "Following" once something is saved. Deeper on light menus, to stay readable.
let savedGreen = NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ? NSColor(srgbRed: 29 / 255, green: 185 / 255, blue: 84 / 255, alpha: 1)
        : NSColor(srgbRed: 20 / 255, green: 131 / 255, blue: 59 / 255, alpha: 1)
}

let nowPlayingURL = "https://wfuv.org/playlist/now-playing"

/// WFUV's membership page rather than the donation form itself, whose address changes.
let supportURL = URL(string: "https://wfuv.org/membership")!

let websiteURL = URL(string: "https://paulcham.github.io/wfuv-menubar/")!
let spotifyHelpURL = URL(string: "https://paulcham.github.io/wfuv-menubar/#spotify")!

/// Spotify lets a personal app serve only five people, so each person who wants to save music
/// registers their own and enters its Client ID in the menu. It's public, not a password.
var spotifyClientID: String {
    UserDefaults.standard.string(forKey: "spotifyClientID") ?? ""
}
let spotifyRedirectURI = "wfuv-menubar://callback"

// MARK: - Now-playing feed

struct NowPlayingResponse: Decodable {
    struct Live: Decodable {
        let artist: String?
        let title: String?
        let album: String?
        let message: String?
        let event_type: String?
    }
    let live: Live?
}

struct Track: Equatable {
    var artist = ""
    var title = ""
    var album = ""
    /// True for a station announcement rather than a song.
    var isAnnouncement = false

    var summary: String {
        [artist, title].filter { !$0.isEmpty }.joined(separator: " – ")
    }

    init() {}

    init(_ live: NowPlayingResponse.Live) {
        artist = Track.clean(live.artist)
        title = Track.clean(live.title)
        album = Track.clean(live.album)
        // Station announcements arrive as a message with no song attached.
        if summary.isEmpty && live.event_type == "GENERICMSG" {
            title = Track.clean(live.message)
            isAnnouncement = true
        }
    }

    private static func clean(_ text: String?) -> String {
        var result = text ?? ""
        let entities = [
            ("&quot;", "\""), ("&#039;", "'"), ("&#39;", "'"),
            ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&"),
        ]
        for (entity, character) in entities {
            result = result.replacingOccurrences(of: entity, with: character)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Streaming services

enum StreamingService: String, CaseIterable {
    case spotify, appleMusic

    var name: String {
        self == .spotify ? "Spotify" : "Apple Music"
    }

    /// A search on the service's website, for when there's no exact page.
    func searchPage(for text: String) -> URL? {
        guard let query = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: self == .spotify
            ? "https://open.spotify.com/search/\(query)" : "https://music.apple.com/search?term=\(query)")
    }

    /// Opens a search in the service's app, or on its website if the app can't be opened.
    @MainActor
    func openSearch(for text: String) {
        guard let query = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return }
        let appAddress = self == .spotify
            ? "spotify:search:\(query)" : "music://music.apple.com/search?term=\(query)"
        for url in [URL(string: appAddress), searchPage(for: text)].compactMap({ $0 }) {
            if NSWorkspace.shared.open(url) { return }
        }
    }
}

/// What a dropdown row points to.
struct MusicLink {
    enum Kind: String {
        case song, album
        case artist = "musicArtist"
    }
    let kind: Kind
    let artist: String
    let name: String

    var searchText: String {
        kind == .artist ? artist : "\(artist) \(name)"
    }
}

/// Finds the exact Apple Music page for a link using Apple's public catalog search.
enum AppleMusicCatalog {
    struct Response: Decodable { let results: [Item] }
    struct Item: Decodable {
        let artistName: String?
        let trackName: String?
        let collectionName: String?
        let collectionArtistName: String?
        let trackViewUrl: String?
        let collectionViewUrl: String?
        let artistLinkUrl: String?
    }

    static func findPage(for link: MusicLink, completion: @escaping (URL?) -> Void) {
        var parts = URLComponents(string: "https://itunes.apple.com/search")!
        parts.queryItems = [
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: link.kind.rawValue),
            URLQueryItem(name: "limit", value: "25"),
            URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US"),
            URLQueryItem(name: "term", value: link.searchText),
        ]
        let request = URLRequest(url: parts.url!, timeoutInterval: 4)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let items = data.flatMap { try? JSONDecoder().decode(Response.self, from: $0) }?.results ?? []
            let page = bestMatch(for: link, in: items)
            DispatchQueue.main.async { completion(page) }
        }.resume()
    }

    private static func bestMatch(for link: MusicLink, in items: [Item]) -> URL? {
        func name(_ item: Item) -> String? {
            switch link.kind {
            case .song: return item.trackName
            case .album: return item.collectionName
            case .artist: return item.artistName
            }
        }
        // Only accept the right artist, so covers and karaoke versions are skipped.
        let matches = items.filter {
            simplify($0.artistName) == simplify(link.artist) && simplify(name($0)) == simplify(link.name)
        }
        // Prefer the artist's own release over a compilation.
        let best = matches.first { $0.collectionArtistName == nil } ?? matches.first
        let address: String?
        switch link.kind {
        case .song: address = best?.trackViewUrl
        case .album: address = best?.collectionViewUrl
        case .artist: address = best?.artistLinkUrl
        }
        return address.flatMap { URL(string: $0) }
    }
}

/// Strips case, accents and punctuation so names can be compared across services.
func simplify(_ text: String?) -> String {
    var result = (text ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    result = result.replacingOccurrences(of: "&", with: "and")
    if result.hasPrefix("the ") { result.removeFirst(4) }
    return result.filter { $0.isLetter || $0.isNumber }
}

/// The title without endings such as " - Remastered 2011" or " (feat. Someone)".
func baseTitle(_ title: String) -> String {
    let cuts = [" - ", " (", " ["].compactMap { title.range(of: $0)?.lowerBound }
    guard let cut = cuts.min() else { return title }
    return String(title[..<cut])
}

/// Treats a deluxe or remastered edition as the same album.
func isSameAlbum(_ first: String, _ second: String) -> Bool {
    simplify(baseTitle(first)) == simplify(baseTitle(second))
}

// MARK: - Spotify account

struct SpotifyMatch {
    let uri: String
    let artistURI: String
    let albumURI: String
    let albumName: String
    let isCompilation: Bool
}

enum SpotifyError: LocalizedError {
    case notConnected
    case badClientID
    case signInFromElsewhere
    case signInFailed(String)
    case status(Int)

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Your Spotify sign-in has expired. Choose Connect Spotify to sign in again."
        case .badClientID:
            return "That doesn't look like a Client ID. It's 32 letters and numbers, "
                + "shown on your app's page at developer.spotify.com."
        case .signInFromElsewhere:
            return "That sign-in was started by a different copy of this app. Quit and delete any extra copies, "
                + "open the one in your Applications folder, and connect Spotify again."
        case .signInFailed(let reason):
            return "Spotify sign-in didn't finish: \(reason)"
        case .status(403):
            return "Spotify refused the request. Add yourself under User Management on developer.spotify.com, "
                + "and check that you have Premium."
        case .status(429):
            return "Spotify is limiting requests right now. Try again in a minute."
        case .status(let code):
            return "Spotify returned an error (\(code)). Try again in a minute."
        }
    }
}

/// Signs in to Spotify, finds songs, and adds them to or removes them from Liked Songs.
@MainActor
final class SpotifyAccount {
    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Double
        let scope: String?
    }
    private struct SearchResponse: Decodable {
        struct Tracks: Decodable { let items: [Item] }
        struct Artist: Decodable { let name: String; let uri: String }
        struct Album: Decodable { let name: String; let uri: String; let album_type: String? }
        struct Item: Decodable {
            let name: String
            let uri: String
            let artists: [Artist]
            let album: Album
        }
        let tracks: Tracks
    }

    private var refreshToken: String?
    private var accessToken: String?
    private var accessTokenExpires = Date.distantPast
    private var refreshTask: Task<String, Error>?
    private var pendingVerifier: String?
    private var pendingState = ""

    private static let scopes = "user-library-read user-library-modify user-follow-read user-follow-modify"

    var isConnected: Bool { refreshToken != nil }

    /// False for a sign-in made before this app asked for permission to follow artists.
    var canFollowArtists: Bool {
        (UserDefaults.standard.string(forKey: "spotifyScopes") ?? "").contains("user-follow-modify")
    }

    // MARK: Sign-in

    func loadSavedSignIn() {
        refreshToken = Keychain.read()
    }

    func startSignIn() {
        let verifier = randomText()
        pendingVerifier = verifier
        pendingState = randomText()
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))

        var parts = URLComponents(string: "https://accounts.spotify.com/authorize")!
        parts.queryItems = [
            URLQueryItem(name: "client_id", value: spotifyClientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: spotifyRedirectURI),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: pendingState),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
        ]
        NSWorkspace.shared.open(parts.url!)
    }

    /// Handles Spotify sending the browser back to the app after sign-in.
    func finishSignIn(with url: URL) async throws {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        // Only accept the answer to a sign-in that this copy of the app just started.
        guard let verifier = pendingVerifier, value("state") == pendingState else {
            throw SpotifyError.signInFromElsewhere
        }
        pendingVerifier = nil
        guard let code = value("code") else {
            throw SpotifyError.signInFailed(value("error") ?? "no code was returned")
        }
        _ = try await requestToken([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": spotifyRedirectURI,
            "client_id": spotifyClientID,
            "code_verifier": verifier,
        ])
    }

    func disconnect() {
        refreshToken = nil
        accessToken = nil
        Keychain.delete()
    }

    private func validToken() async throws -> String {
        if let accessToken, accessTokenExpires > Date() { return accessToken }
        if let refreshTask { return try await refreshTask.value }
        guard let refreshToken else { throw SpotifyError.notConnected }

        let task = Task {
            try await requestToken([
                "grant_type": "refresh_token",
                "refresh_token": refreshToken,
                "client_id": spotifyClientID,
            ])
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func requestToken(_ fields: [String: String]) async throws -> String {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = fields
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            if fields["grant_type"] == "refresh_token" && status == 400 {
                disconnect()
                throw SpotifyError.notConnected
            }
            throw SpotifyError.status(status)
        }
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)
        accessToken = token.access_token
        accessTokenExpires = Date().addingTimeInterval(token.expires_in - 60)
        if let scope = token.scope {
            UserDefaults.standard.set(scope, forKey: "spotifyScopes")
        }
        if let newRefreshToken = token.refresh_token {
            refreshToken = newRefreshToken
            Keychain.save(newRefreshToken)
        }
        return token.access_token
    }

    // MARK: Songs

    func findSong(_ track: Track) async throws -> SpotifyMatch? {
        let searches = ["track:\"\(track.title)\" artist:\"\(track.artist)\"", "\(track.artist) \(track.title)"]
        for search in searches {
            let data = try await send("GET", "/search", [
                URLQueryItem(name: "type", value: "track"),
                URLQueryItem(name: "limit", value: "10"),
                URLQueryItem(name: "q", value: search),
            ])
            let items = try JSONDecoder().decode(SearchResponse.self, from: data).tracks.items
            if let match = bestMatch(for: track, in: items) { return match }
        }
        return nil
    }

    func isSaved(_ uri: String) async throws -> Bool {
        let data = try await send("GET", "/me/library/contains", [URLQueryItem(name: "uris", value: uri)])
        return try JSONDecoder().decode([Bool].self, from: data).first ?? false
    }

    func setSaved(_ saved: Bool, uri: String) async throws {
        _ = try await send(saved ? "PUT" : "DELETE", "/me/library", [URLQueryItem(name: "uris", value: uri)])
    }

    /// Picks the right recording, or nothing: better no like button than liking the wrong song.
    private func bestMatch(for track: Track, in items: [SearchResponse.Item]) -> SpotifyMatch? {
        let wantedTitle = simplify(track.title)
        let wantedBase = simplify(baseTitle(track.title))
        let wantedArtist = simplify(track.artist)
        let otherVersions = ["live", "remix", "karaoke", "cover", "instrumental", "demo", "acoustic"]

        var best: (score: Int, match: SpotifyMatch)?
        for item in items {
            let exactArtist = item.artists.first { simplify($0.name) == wantedArtist }
            // WFUV sometimes lists guests with the artist, as in "Artist feat. Someone".
            let leadArtist = item.artists.first.flatMap { lead -> SearchResponse.Artist? in
                let name = simplify(lead.name)
                return name.count > 2 && wantedArtist.hasPrefix(name) ? lead : nil
            }
            guard let artist = exactArtist ?? leadArtist else { continue }

            let exactTitle = simplify(item.name) == wantedTitle
            guard exactTitle || simplify(baseTitle(item.name)) == wantedBase else { continue }
            if !exactTitle {
                let extra = item.name.dropFirst(baseTitle(item.name).count).lowercased()
                if otherVersions.contains(where: { extra.contains($0) && !track.title.lowercased().contains($0) }) {
                    continue
                }
            }

            let isCompilation = item.album.album_type == "compilation"
            var score = 0
            if !track.album.isEmpty && isSameAlbum(item.album.name, track.album) { score += 4 }
            if exactTitle { score += 2 }
            if !isCompilation { score += 1 }
            if score > (best?.score ?? -1) {
                best = (score, SpotifyMatch(
                    uri: item.uri, artistURI: artist.uri, albumURI: item.album.uri,
                    albumName: item.album.name, isCompilation: isCompilation))
            }
        }
        return best?.match
    }

    private func send(_ method: String, _ path: String, _ query: [URLQueryItem]) async throws -> Data {
        for attempt in 1...2 {
            let token = try await validToken()
            var parts = URLComponents(string: "https://api.spotify.com/v1" + path)!
            parts.queryItems = query
            var request = URLRequest(url: parts.url!, timeoutInterval: 10)
            request.httpMethod = method
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if method != "GET" { request.httpBody = Data() }

            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 && attempt == 1 {
                accessToken = nil
                continue
            }
            guard (200..<300).contains(status) else { throw SpotifyError.status(status) }
            return data
        }
        throw SpotifyError.status(401)
    }

    private func randomText() -> String {
        base64URL(Data((0..<48).map { _ in UInt8.random(in: 0...255) }))
    }

    private func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Keeps the Spotify sign-in in the Mac's keychain.
enum Keychain {
    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "WFUV Menu Bar",
        kSecAttrAccount as String: "Spotify sign-in",
    ]

    static func read() -> String? {
        var query = item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ text: String) {
        let value: [String: Any] = [kSecValueData as String: Data(text.utf8)]
        if SecItemUpdate(item as CFDictionary, value as CFDictionary) == errSecItemNotFound {
            SecItemAdd(item.merging(value) { $1 } as CFDictionary, nil)
        }
    }

    static func delete() {
        SecItemDelete(item as CFDictionary)
    }
}

// MARK: - Updates

/// A release on this project's GitHub page.
struct Release: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
        let digest: String?
    }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }
}

enum UpdateError: LocalizedError {
    case cannotCheck
    case cannotVerify
    case cannotReplace
    case toolFailed(String)

    var errorDescription: String? {
        switch self {
        case .cannotCheck:
            return "Couldn't reach GitHub to look for updates. Check your internet connection and try again."
        case .cannotVerify:
            return "The download didn't match the published version, so it wasn't installed."
        case .cannotReplace:
            return "The app can't update itself from where it is now. Move it to your Applications folder, "
                + "or download the new version and replace it yourself."
        case .toolFailed(let step):
            return "The update stopped while \(step). Your current version hasn't been changed."
        }
    }
}

/// Finds new versions on GitHub and swaps them in. Nothing is installed without a click.
enum Updater {
    private static let releasesURL = URL(
        string: "https://api.github.com/repos/paulcham/wfuv-menubar/releases?per_page=100")!
    private static let installerName = "WFUV-Menu-Bar.dmg"
    private static let appName = "WFUV Menu Bar.app"

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// The newest Mac release. The Windows app's releases are in the same list, tagged windows-vX.Y.Z.
    static func newest(in releases: [Release]) -> Release? {
        releases
            .filter { release in
                !release.draft && !release.prerelease && release.tag_name.hasPrefix("v")
                    && release.assets.contains { $0.name == installerName }
            }
            .max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
    }

    /// Returns the newest release if it's newer than this copy.
    static func findUpdate() async throws -> Release? {
        let request = URLRequest(url: releasesURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let releases = try? JSONDecoder().decode([Release].self, from: data) else {
            throw UpdateError.cannotCheck
        }
        guard let release = newest(in: releases) else { return nil }
        let isNewer = release.version.compare(currentVersion, options: .numeric) == .orderedDescending
        return isNewer ? release : nil
    }

    /// Downloads, checks and swaps in the new version. The old one stays put if any step fails.
    static func install(_ release: Release) async throws {
        let files = FileManager.default
        let app = Bundle.main.bundleURL
        // macOS runs a freshly downloaded app from a hidden read-only copy until it's moved.
        guard !app.path.contains("/AppTranslocation/"), !app.path.hasPrefix("/Volumes/"),
              files.isWritableFile(atPath: app.deletingLastPathComponent().path),
              files.isWritableFile(atPath: app.path) else { throw UpdateError.cannotReplace }

        guard let asset = release.assets.first(where: { $0.name == installerName }),
              asset.browser_download_url.scheme == "https", asset.browser_download_url.host == "github.com",
              let digest = asset.digest, digest.hasPrefix("sha256:") else { throw UpdateError.cannotVerify }

        let work = files.temporaryDirectory.appendingPathComponent("wfuv-update-\(UUID().uuidString)")
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        guard let (data, response) = try? await URLSession.shared.data(from: asset.browser_download_url),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw UpdateError.toolFailed("downloading")
        }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard "sha256:" + hash == digest.lowercased() else { throw UpdateError.cannotVerify }
        let installer = work.appendingPathComponent(installerName)
        try data.write(to: installer)

        // Stage the new app on the same disk as the old one, so the swap is a single move.
        let staging = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: staging) }
        let newApp = staging.appendingPathComponent(appName)

        let volume = work.appendingPathComponent("volume")
        try files.createDirectory(at: volume, withIntermediateDirectories: true)
        try await run("/usr/bin/hdiutil", [
            "attach", installer.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", volume.path,
        ], while: "opening the download")
        do {
            try await run("/usr/bin/ditto", [volume.appendingPathComponent(appName).path, newApp.path],
                          while: "copying the new version")
        } catch {
            try? await run("/usr/bin/hdiutil", ["detach", volume.path, "-force"], while: "closing the download")
            throw error
        }
        try? await run("/usr/bin/hdiutil", ["detach", volume.path, "-force"], while: "closing the download")

        try await run("/usr/bin/codesign", ["--verify", "--strict", newApp.path], while: "checking the new version")
        let info = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info?["CFBundleShortVersionString"] as? String == release.version else {
            throw UpdateError.cannotVerify
        }

        do {
            _ = try files.replaceItemAt(app, withItemAt: newApp)
        } catch {
            throw UpdateError.cannotReplace
        }
    }

    /// Starts the new version, then quits this one. Waiting for the launch to succeed first
    /// matters: macOS can refuse to open an app that's in the middle of quitting.
    @MainActor
    static func relaunch() async {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        do {
            _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
        } catch {
            reopenAfterQuitting()
        }
        NSApp.terminate(nil)
    }

    /// The backup plan: a small script that keeps trying for a few seconds once this copy has gone.
    private static func reopenAfterQuitting() {
        let script = """
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            for attempt in 1 2 3 4 5 6; do sleep 1; /usr/bin/open "$2" && exit; done
            """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        process.arguments = [
            "/bin/sh", "-c", script, "relaunch",
            String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    private static func run(_ tool: String, _ arguments: [String], while step: String) async throws {
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: UpdateError.toolFailed(step))
            }
        }
        guard status == 0 else { throw UpdateError.toolFailed(step) }
    }
}

// MARK: - Menu bar lettering

/// Draws "WFUV" in block letters, 10 points tall. Each letter is its width and its outline.
func makeLettering(color: NSColor) -> NSImage {
    let letters: [(width: CGFloat, outline: [(CGFloat, CGFloat)])] = [
        (11.6, [(0, 0), (2.7, 0), (3.6, 5.9), (4.6, 0), (7, 0), (8, 5.9), (8.9, 0), (11.6, 0),
                (9.6, 10), (6.8, 10), (5.8, 4.8), (4.8, 10), (2, 10)]),
        (6.2, [(0, 0), (6.2, 0), (6.2, 2.4), (2.6, 2.4), (2.6, 4), (5.5, 4), (5.5, 6.4),
               (2.6, 6.4), (2.6, 10), (0, 10)]),
        (7.4, [(0, 0), (2.6, 0), (2.6, 7.6), (4.8, 7.6), (4.8, 0), (7.4, 0), (7.4, 8.8),
               (6.2, 10), (1.2, 10), (0, 8.8)]),
        (8.2, [(0, 0), (2.8, 0), (4.1, 6.2), (5.4, 0), (8.2, 0), (5.6, 10), (2.6, 10)]),
    ]
    let gap: CGFloat = 1.1
    let width = letters.reduce(-gap) { $0 + $1.width + gap }

    let image = NSImage(size: NSSize(width: width, height: 10), flipped: true) { _ in
        color.setFill()
        var x: CGFloat = 0
        for letter in letters {
            let path = NSBezierPath()
            for (index, point) in letter.outline.enumerated() {
                let position = NSPoint(x: x + point.0, y: point.1)
                if index == 0 { path.move(to: position) } else { path.line(to: position) }
            }
            path.close()
            path.fill()
            x += letter.width + gap
        }
        return true
    }
    image.accessibilityDescription = "WFUV"
    return image
}

// MARK: - Dropdown rows

/// The row buttons, drawn as one set: same 18-point grid, same line weight, colored by the button.
/// The website draws the same shapes.
enum RowIcon {
    case plus, saved, link, copied, open

    static let size: CGFloat = 18
    static let lineWidth: CGFloat = 1.4

    var image: NSImage {
        let image = NSImage(size: NSSize(width: Self.size, height: Self.size), flipped: true) { _ in
            NSColor.black.set()
            switch self {
            case .plus:
                Self.stroke(NSBezierPath(ovalIn: NSRect(x: 1.4, y: 1.4, width: 15.2, height: 15.2)))
                Self.stroke(Self.path("M 9 5.5 L 9 12.5 M 5.5 9 L 12.5 9"))
            case .saved:
                // A solid circle with the check mark cut out of it.
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                NSBezierPath(ovalIn: NSRect(x: 0.7, y: 0.7, width: 16.6, height: 16.6)).fill()
                context.setBlendMode(.clear)
                Self.stroke(Self.path("M 5.6 9.3 L 8 11.7 L 12.5 6.7"), width: 1.7)
                context.endTransparencyLayer()
            case .link:
                Self.stroke(Self.path("M 7.35 10.65 C 8.00 11.30 8.88 11.66 9.79 11.66 C 10.70 11.66 11.58 11.30 12.23 10.65 L 15.18 7.70 C 16.52 6.36 16.52 4.16 15.18 2.82 C 13.84 1.48 11.64 1.48 10.30 2.82 L 8.85 4.27 M 10.65 7.35 C 10.00 6.70 9.12 6.34 8.21 6.34 C 7.30 6.34 6.42 6.70 5.77 7.35 L 2.82 10.30 C 1.48 11.64 1.48 13.84 2.82 15.18 C 4.16 16.52 6.36 16.52 7.70 15.18 L 9.15 13.73"))
            case .copied:
                Self.stroke(Self.path("M 3.6 9.5 L 7.2 13.1 L 14.4 5.1"))
            case .open:
                let box = NSRect(x: 1.9, y: 1.9, width: 14.2, height: 14.2)
                Self.stroke(NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4))
                Self.stroke(Self.path("M 6.3 11.7 L 11.7 6.3 M 7.4 6.3 L 11.7 6.3 L 11.7 10.6"))
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func stroke(_ path: NSBezierPath, width: CGFloat = RowIcon.lineWidth) {
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }

    /// Reads the M (move), L (line) and C (curve) steps of an SVG path.
    private static func path(_ steps: String) -> NSBezierPath {
        let path = NSBezierPath()
        var words = steps.split(separator: " ")[...]
        func point() -> NSPoint {
            let x = Double(words.removeFirst()) ?? 0
            let y = Double(words.removeFirst()) ?? 0
            return NSPoint(x: x, y: y)
        }
        while let step = words.popFirst() {
            switch step {
            case "M":
                path.move(to: point())
            case "L":
                path.line(to: point())
            default:
                let first = point()
                let second = point()
                path.curve(to: point(), controlPoint1: first, controlPoint2: second)
            }
        }
        return path
    }
}

/// One row of the dropdown: label, value, then buttons to save or follow, copy a link, and open the page.
@MainActor
final class SongRowView: NSView {
    enum Action {
        case none
        case add(isSaved: Bool)
        case follow(isFollowing: Bool)
    }

    var onOpen: @MainActor () -> Void = {}
    var onAction: @MainActor () -> Void = {}
    var onCopyLink: @MainActor () -> Void = {}

    private static let margin: CGFloat = 14
    private static let valueX: CGFloat = 66
    private static let actionSpace: CGFloat = 76
    private static let iconSize: CGFloat = 20
    private static let iconGap: CGFloat = 8
    private static let longestValue: CGFloat = 320

    private let labelField = NSTextField(labelWithString: "")
    private let valueField = NSTextField(labelWithString: "")
    private let addButton = MenuButton()
    private let followButton = FollowButton()
    private let linkButton = MenuButton()
    private let serviceButton = MenuButton()
    private var canOpen = false
    private var copyCount = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width]

        let size = NSFont.menuFont(ofSize: 0).pointSize
        labelField.font = .systemFont(ofSize: size)
        labelField.textColor = .secondaryLabelColor
        valueField.lineBreakMode = .byTruncatingTail

        for button in [addButton, linkButton, serviceButton] {
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
        }
        for button in [addButton, followButton] {
            button.target = self
            button.action = #selector(actionClicked)
        }
        linkButton.target = self
        linkButton.action = #selector(linkClicked)
        showLinkIcon()
        serviceButton.image = RowIcon.open.image
        serviceButton.contentTintColor = .labelColor
        serviceButton.target = self
        serviceButton.action = #selector(serviceClicked)
        for view in [labelField, valueField, addButton, followButton, linkButton, serviceButton] {
            addSubview(view)
        }
    }

    required init?(coder: NSCoder) { return nil }

    func update(label: String, value: String, action: Action, serviceName: String) {
        let size = NSFont.menuFont(ofSize: 0).pointSize
        canOpen = !value.isEmpty
        labelField.stringValue = label
        valueField.stringValue = canOpen ? value : "Not listed"
        valueField.font = .systemFont(ofSize: size, weight: canOpen ? .semibold : .regular)
        valueField.textColor = canOpen ? .labelColor : .tertiaryLabelColor
        valueField.toolTip = canOpen ? value : nil

        serviceButton.isHidden = !canOpen
        describe(serviceButton, as: "Open in \(serviceName)")
        linkButton.isHidden = !canOpen

        addButton.isHidden = true
        followButton.isHidden = true
        switch action {
        case .none:
            break
        case .add(let isSaved):
            addButton.isHidden = false
            addButton.image = (isSaved ? RowIcon.saved : RowIcon.plus).image
            addButton.contentTintColor = isSaved ? savedGreen : .labelColor
            describe(addButton, as: isSaved ? "Saved on \(serviceName). Click to remove." : "Save on \(serviceName)")
        case .follow(let isFollowing):
            followButton.isHidden = false
            followButton.isFollowing = isFollowing
            describe(followButton, as: isFollowing ? "Following. Click to unfollow." : "Follow on \(serviceName)")
        }
        needsLayout = true
    }

    /// The width that shows the whole value. The space for the button is always reserved,
    /// so the menu doesn't change size when a button's state does.
    var idealWidth: CGFloat {
        let value = min(valueField.intrinsicContentSize.width.rounded(.up) + 4, Self.longestValue)
        return Self.valueX + value + 12 + Self.actionSpace + Self.iconGap
            + Self.iconSize + Self.iconGap + Self.iconSize + Self.margin
    }

    override func layout() {
        super.layout()
        func place(_ view: NSView, x: CGFloat, width: CGFloat, height: CGFloat) {
            view.frame = NSRect(x: x, y: ((bounds.height - height) / 2).rounded(), width: width, height: height)
        }
        let iconX = bounds.width - Self.margin - Self.iconSize
        let linkX = iconX - Self.iconGap - Self.iconSize
        let actionRight = linkX - Self.iconGap
        let textHeight = valueField.intrinsicContentSize.height

        place(labelField, x: Self.margin, width: Self.valueX - Self.margin, height: textHeight)
        place(valueField, x: Self.valueX, width: max(0, actionRight - Self.actionSpace - 12 - Self.valueX), height: textHeight)
        place(addButton, x: actionRight - Self.iconSize, width: Self.iconSize, height: Self.iconSize)
        // Icons sit 1 point inside their buttons, so move the outline in to line up with the plus.
        place(followButton, x: actionRight - 1 - followButton.idealWidth, width: followButton.idealWidth,
              height: RowIcon.size)
        place(linkButton, x: linkX, width: Self.iconSize, height: Self.iconSize)
        place(serviceButton, x: iconX, width: Self.iconSize, height: Self.iconSize)
    }

    /// Clicking the text opens the page too, the same as clicking the icon.
    override func mouseUp(with event: NSEvent) {
        if canOpen && bounds.contains(convert(event.locationInWindow, from: nil)) { onOpen() }
    }

    @objc private func actionClicked() { onAction() }
    @objc private func linkClicked() { onCopyLink() }
    @objc private func serviceClicked() { onOpen() }

    /// Turns the link button into a check mark for a moment.
    func showLinkCopied() {
        copyCount += 1
        let thisCopy = copyCount
        linkButton.image = RowIcon.copied.image
        linkButton.contentTintColor = savedGreen
        describe(linkButton, as: "Link copied")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.copyCount == thisCopy else { return }
            self.showLinkIcon()
        }
    }

    private func showLinkIcon() {
        linkButton.image = RowIcon.link.image
        linkButton.contentTintColor = .labelColor
        describe(linkButton, as: "Copy link")
    }

    private func describe(_ button: NSButton, as text: String) {
        button.toolTip = text
        button.setAccessibilityLabel(text)
    }
}

/// A button that responds to the first click inside a menu.
class MenuButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// An outlined "Follow" button that turns green and reads "Following".
final class FollowButton: MenuButton {
    var isFollowing = false {
        didSet { needsDisplay = true }
    }

    private var color: NSColor {
        let color = isFollowing ? savedGreen : NSColor.labelColor
        return isHighlighted ? color.withAlphaComponent(0.5) : color
    }

    private var text: NSAttributedString {
        NSAttributedString(string: isFollowing ? "Following" : "Follow", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: color,
        ])
    }

    var idealWidth: CGFloat { text.size().width.rounded(.up) + 18 }

    override func draw(_ dirtyRect: NSRect) {
        let frame = bounds.insetBy(dx: RowIcon.lineWidth / 2, dy: RowIcon.lineWidth / 2)
        let outline = NSBezierPath(roundedRect: frame, xRadius: frame.height / 2, yRadius: frame.height / 2)
        outline.lineWidth = RowIcon.lineWidth
        color.setStroke()
        outline.stroke()
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, PanelActions {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let player = AVPlayer()

    private let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let songItem = NSMenuItem()
    private let artistItem = NSMenuItem()
    private let albumItem = NSMenuItem()
    private let songRow = SongRowView(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
    private let artistRow = SongRowView(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
    private let albumRow = SongRowView(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
    private let spotifyStatusItem = NSMenuItem(
        title: "", action: #selector(AppDelegate.spotifyStatusClicked), keyEquivalent: "")
    private let disconnectItem = NSMenuItem(
        title: "Disconnect Spotify", action: #selector(AppDelegate.disconnectSpotify), keyEquivalent: "")
    private let updateItem = NSMenuItem(
        title: "Check for Updates…", action: #selector(AppDelegate.updateItemClicked), keyEquivalent: "")
    private var isUpdating = false
    private let playItem = NSMenuItem(title: "", action: #selector(AppDelegate.togglePlay), keyEquivalent: "p")

    private let playingLogo = makeLettering(color: wfuvRed)
    private let pausedLogo: NSImage = {
        // A template image follows the menu bar's own black or white.
        let image = makeLettering(color: .black)
        image.isTemplate = true
        return image
    }()

    private var service = StreamingService.spotify
    private var serviceItems: [NSMenuItem] = []

    /// The Basic look is this menu. The others are drawn in Panels.swift.
    private let menu = NSMenu()
    private var lookItems: [NSMenuItem] = []
    private let panelModel = PanelModel()
    private lazy var panel = PanelController(model: panelModel)

    private enum LookupState {
        case checking, notFound, found
        case failed(Error)
    }
    private let spotify = SpotifyAccount()
    private var spotifyMatch: SpotifyMatch?
    private var lookupState = LookupState.checking
    /// Spotify addresses of the current song, artist and album that are already in the library.
    private var savedURIs: Set<String> = []
    private var pendingURIs: Set<String> = []
    private var flashText: String?

    private var track = Track()
    private var lastFeedSuccess = Date.distantPast
    private var wantsToPlay = false
    private var hasPlayed = false
    private var notPlayingSince: Date?
    private var connectedAt = Date.distantPast
    private var connectionHasPlayed = false
    private var failedConnections = 0
    private var recentDrops: [Date] = []
    private var activity: NSObjectProtocol?
    private let log = Logger(subsystem: "io.github.paulcham.wfuv-menubar", category: "stream")
    private var streamIndex = 0
    private var playerObservation: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let savedService = UserDefaults.standard.string(forKey: "streamingService")
            .flatMap(StreamingService.init(rawValue:))
        buildMenu()
        use(Look.saved)
        use(savedService ?? .spotify)
        setUpMediaKeys()

        playerObservation = player.observe(\.timeControlStatus) { [weak self] _, _ in
            DispatchQueue.main.async { self?.render() }
        }

        let feedTimer = Timer(timeInterval: 10, target: self, selector: #selector(fetchNowPlaying),
                              userInfo: nil, repeats: true)
        let watchdog = Timer(timeInterval: 1, target: self, selector: #selector(checkStream),
                             userInfo: nil, repeats: true)
        RunLoop.main.add(feedTimer, forMode: .common)
        RunLoop.main.add(watchdog, forMode: .common)

        let updateTimer = Timer(timeInterval: 24 * 60 * 60, target: self, selector: #selector(checkQuietly),
                                userInfo: nil, repeats: true)
        RunLoop.main.add(updateTimer, forMode: .common)
        checkQuietly()

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)

        for name in [NSNotification.Name.AVPlayerItemDidPlayToEndTime, .AVPlayerItemFailedToPlayToEndTime] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(streamEnded(_:)), name: name, object: nil)
        }

        // Never start playing without a click: the app also opens after installs and updates.
        render()

        DispatchQueue.main.async {
            self.spotify.loadSavedSignIn()
            self.lookUpOnSpotify()
            if savedService == nil { self.askForService() }
        }
    }

    // MARK: Looks

    @objc private func chooseLookItem(_ sender: NSMenuItem) {
        if let look = (sender.representedObject as? String).flatMap(Look.init(rawValue:)) { chooseLook(look) }
    }

    /// Switches right away and leaves the new look open, so it's easy to try them all.
    func chooseLook(_ look: Look) {
        let previous = panelModel.look
        guard look != previous else { return }
        Look.saved = look
        use(look)
        guard look == .basic || previous == .basic else { return }  // The open panel redraws itself.
        closeDropdown()
        DispatchQueue.main.async {
            if look == .basic { self.statusItem.button?.performClick(nil) } else { self.togglePanel() }
        }
    }

    private func use(_ look: Look) {
        panelModel.look = look
        for item in lookItems {
            item.state = item.representedObject as? String == look.rawValue ? .on : .off
        }
        // With a menu attached, macOS opens it on a click. Without one, the click comes to togglePanel.
        statusItem.menu = look == .basic ? menu : nil
    }

    @objc private func togglePanel() {
        guard let button = statusItem.button else { return }
        if panel.isOpen { panel.close() } else { panel.open(under: button) }
    }

    private func closeDropdown() {
        menu.cancelTracking()
        panel.close()
    }

    /// Before showing an alert, which would otherwise open behind the panel.
    private func comeForward() {
        closeDropdown()
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Updates

    /// Looks once a day. A new version only changes the menu item; it never interrupts.
    @objc private func checkQuietly() {
        Task {
            guard !isUpdating, let update = try? await Updater.findUpdate() else { return }
            showInMenu(update)
        }
    }

    private func showInMenu(_ update: Release) {
        updateItem.title = "Update to Version \(update.version)…"
        panelModel.hasUpdate = true
        render()
    }

    @objc func updateItemClicked() {
        guard !isUpdating else { return }
        Task {
            do {
                if let update = try await Updater.findUpdate() {
                    showInMenu(update)
                    offer(update)
                } else {
                    tellUser("You have the latest version", "WFUV Menu Bar \(Updater.currentVersion)")
                }
            } catch {
                tellUser("Couldn't check for updates", error.localizedDescription)
            }
        }
    }

    private func offer(_ update: Release) {
        let alert = NSAlert()
        alert.messageText = "Version \(update.version) is available"
        alert.informativeText = "You have version \(Updater.currentVersion). "
            + "The app will close and reopen. If WFUV is playing, press Play again afterward."
        alert.addButton(withTitle: "Update")
        alert.addButton(withTitle: "Not Now")
        comeForward()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        isUpdating = true
        updateItem.isEnabled = false
        flashText = "Updating…"
        render()
        Task {
            do {
                try await Updater.install(update)
                pause()  // So the old and new versions don't play over each other.
                await Updater.relaunch()
            } catch {
                isUpdating = false
                updateItem.isEnabled = true
                flashText = nil
                render()
                offerDownload(after: error)
            }
        }
    }

    private func offerDownload(after error: Error) {
        let alert = NSAlert()
        alert.messageText = "Couldn't install the update"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "Open Download Page")
        alert.addButton(withTitle: "Cancel")
        comeForward()
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(websiteURL) }
    }

    private func tellUser(_ message: String, _ details: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = details
        comeForward()
        alert.runModal()
    }

    // MARK: Streaming service

    private func askForService() {
        let alert = NSAlert()
        alert.messageText = "Which streaming service do you use?"
        alert.informativeText = "WFUV will open songs, artists and albums there. "
            + "You can change this any time in the app's settings."
        for service in StreamingService.allCases {
            alert.addButton(withTitle: service.name)
        }
        comeForward()
        let choice = alert.runModal() == .alertFirstButtonReturn ? StreamingService.spotify : .appleMusic
        UserDefaults.standard.set(choice.rawValue, forKey: "streamingService")
        use(choice)
    }

    @objc func chooseService(_ sender: NSMenuItem) {
        guard let choice = (sender.representedObject as? String).flatMap(StreamingService.init(rawValue:)) else { return }
        chooseService(named: choice)
    }

    func chooseService(named choice: StreamingService) {
        UserDefaults.standard.set(choice.rawValue, forKey: "streamingService")
        use(choice)
    }

    private func use(_ newService: StreamingService) {
        service = newService
        for item in serviceItems {
            item.state = item.representedObject as? String == newService.rawValue ? .on : .off
        }
        lookUpOnSpotify()
    }

    private func currentLink(_ kind: MusicLink.Kind) -> MusicLink {
        let name: String
        switch kind {
        case .song: name = track.title
        case .artist: name = track.artist
        case .album: name = albumToShow
        }
        return MusicLink(kind: kind, artist: track.artist, name: name)
    }

    /// Copies a web link that works for anyone, with or without the service's app.
    func copyLink(_ kind: MusicLink.Kind, onCopied: @escaping @MainActor () -> Void) {
        let link = currentLink(kind)
        let service = self.service
        func putOnClipboard(_ page: URL?) {
            guard let url = page ?? service.searchPage(for: link.searchText) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            onCopied()
        }

        if service == .spotify {
            // "spotify:track:abc" is the same page as "https://open.spotify.com/track/abc".
            let parts = spotifyPage(for: link)?.absoluteString.split(separator: ":") ?? []
            putOnClipboard(parts.count == 3 ? URL(string: "https://open.spotify.com/\(parts[1])/\(parts[2])") : nil)
        } else {
            AppleMusicCatalog.findPage(for: link) { page in
                // Drop Apple's tracking tag but keep "i", which picks the song within its album.
                var parts = page.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
                let kept = parts?.queryItems?.filter { $0.name == "i" } ?? []
                parts?.queryItems = kept.isEmpty ? nil : kept
                putOnClipboard(parts?.url)
            }
        }
    }

    func open(_ kind: MusicLink.Kind) {
        closeDropdown()
        let link = currentLink(kind)
        guard service == .appleMusic else {
            if let page = spotifyPage(for: link), NSWorkspace.shared.open(page) { return }
            service.openSearch(for: link.searchText)
            return
        }
        AppleMusicCatalog.findPage(for: link) { page in
            if let page, var parts = URLComponents(url: page, resolvingAgainstBaseURL: false) {
                parts.scheme = "music"  // Opens the Music app rather than the browser.
                if let url = parts.url, NSWorkspace.shared.open(url) { return }
            }
            StreamingService.appleMusic.openSearch(for: link.searchText)
        }
    }

    // MARK: Saving to Spotify

    /// Spotify sends the browser back here after sign-in.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.scheme == "wfuv-menubar" && $0.host == "callback" }) else { return }
        Task {
            do {
                try await spotify.finishSignIn(with: url)
                flash("Spotify connected")
            } catch {
                show(error)
            }
            lookUpOnSpotify()
        }
    }

    @objc func spotifyStatusClicked() {
        closeDropdown()
        guard spotify.isConnected else {
            if spotifyClientID.isEmpty { enterClientID() } else { spotify.startSignIn() }
            return
        }
        if case .failed(let error) = lookupState {
            show(error)
            lookUpOnSpotify()
        }
    }

    /// Asks for the person's own Spotify Client ID, then starts signing in.
    @objc func enterClientID() {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "Client ID"
        field.stringValue = spotifyClientID

        let alert = NSAlert()
        alert.messageText = "Enter your Spotify Client ID"
        alert.informativeText = "Saving music needs a free Client ID from Spotify and a Premium account. It takes about "
            + "five minutes to set up."
        alert.accessoryView = field
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "How to Get One")
        alert.window.initialFirstResponder = field
        comeForward()

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let clientID = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isClientID(clientID) else {
                show(SpotifyError.badClientID)
                return
            }
            connect(clientID: clientID)
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open(spotifyHelpURL)
        default:
            break
        }
    }

    private func isClientID(_ text: String) -> Bool {
        text.count == 32 && text.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private func connect(clientID: String) {
        if clientID != spotifyClientID { spotify.disconnect() }
        UserDefaults.standard.set(clientID, forKey: "spotifyClientID")
        lookUpOnSpotify()
        spotify.startSignIn()
    }

    func saveOrFollow(_ kind: MusicLink.Kind) {
        switch kind {
        case .song: toggleSaved(spotifyMatch?.uri)
        case .artist: followOrUnfollowArtist()
        case .album: toggleSaved(albumURI)
        }
    }

    private func followOrUnfollowArtist() {
        guard spotify.canFollowArtists else {
            // This sign-in predates the permission to follow artists, so ask for it now.
            closeDropdown()
            spotify.startSignIn()
            return
        }
        toggleSaved(spotifyMatch?.artistURI)
    }

    @objc func disconnectSpotify() {
        spotify.disconnect()
        spotifyMatch = nil
        render()
    }

    /// Finds the current song on Spotify, and whether it, its artist and its album are already saved.
    private func lookUpOnSpotify() {
        spotifyMatch = nil
        savedURIs = []
        lookupState = .checking
        render()
        guard service == .spotify, spotify.isConnected, !track.isAnnouncement,
              !track.artist.isEmpty, !track.title.isEmpty else { return }

        let song = track
        Task {
            var match: SpotifyMatch?
            var saved: Set<String> = []
            var state = LookupState.notFound
            do {
                match = try await spotify.findSong(song)
                if let match {
                    var uris = [match.uri, match.albumURI]
                    if spotify.canFollowArtists { uris.append(match.artistURI) }
                    for uri in uris {
                        if try await spotify.isSaved(uri) { saved.insert(uri) }
                    }
                    state = .found
                }
            } catch {
                state = .failed(error)
            }
            guard song == track else { return }  // The next song has already started.
            spotifyMatch = match
            savedURIs = saved
            lookupState = state
            render()
        }
    }

    /// Saves or removes right away in the menu, and changes it back if Spotify says no.
    private func toggleSaved(_ uri: String?) {
        guard let uri, !pendingURIs.contains(uri) else { return }
        let save = !savedURIs.contains(uri)
        pendingURIs.insert(uri)
        mark(uri, saved: save)
        Task {
            do {
                try await spotify.setSaved(save, uri: uri)
                pendingURIs.remove(uri)
            } catch {
                pendingURIs.remove(uri)
                mark(uri, saved: !save)
                closeDropdown()
                show(error)
            }
        }
    }

    private func mark(_ uri: String, saved: Bool) {
        if saved { savedURIs.insert(uri) } else { savedURIs.remove(uri) }
        render()
    }

    /// The Spotify album, but only if it's the one shown in the menu.
    private var albumURI: String? {
        guard let match = spotifyMatch, !albumToShow.isEmpty,
              isSameAlbum(match.albumName, albumToShow) else { return nil }
        return match.albumURI
    }

    private func spotifyPage(for link: MusicLink) -> URL? {
        guard let match = spotifyMatch else { return nil }
        switch link.kind {
        case .song: return URL(string: match.uri)
        case .artist: return URL(string: match.artistURI)
        case .album:
            return albumURI.flatMap { URL(string: $0) }
        }
    }

    /// WFUV's album name, or Spotify's when WFUV doesn't send one.
    private var albumToShow: String {
        if track.album.isEmpty, service == .spotify, let match = spotifyMatch, !match.isCompilation {
            return match.albumName
        }
        return track.album
    }

    /// The only Spotify item outside the rows: connecting, or a problem to look at.
    private func renderSpotifyStatus(visible: Bool) {
        disconnectItem.isHidden = !spotify.isConnected
        spotifyStatusItem.isHidden = true
        guard service == .spotify else { return }

        if !spotify.isConnected {
            spotifyStatusItem.title = "Connect Spotify to Save Music…"
            spotifyStatusItem.isHidden = false
        } else if visible, case .failed = lookupState {
            spotifyStatusItem.title = "Can't Reach Spotify…"
            spotifyStatusItem.isHidden = false
        }
    }

    /// Shows a short confirmation in the menu bar, then goes back to the song.
    private func flash(_ text: String) {
        flashText = text
        render()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            self.flashText = nil
            self.render()
        }
    }

    private func show(_ error: Error) {
        render()
        let alert = NSAlert()
        alert.messageText = "Spotify"
        alert.informativeText = error.localizedDescription
        comeForward()
        alert.runModal()
    }

    // MARK: Playback

    @objc func togglePlay() {
        wantsToPlay ? pause() : play()
    }

    private func play() {
        wantsToPlay = true
        hasPlayed = true
        streamIndex = 0
        failedConnections = 0
        recentDrops = []
        if activity == nil {
            // Stops macOS slowing the app down in the background. The Mac can still go to sleep.
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Playing WFUV")
        }
        connect()
        fetchNowPlaying()
    }

    private func pause() {
        wantsToPlay = false
        notPlayingSince = nil
        player.pause()
        // Drop the connection so pressing play rejoins the live broadcast.
        player.replaceCurrentItem(with: nil)
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        render()
    }

    private func connect() {
        notPlayingSince = Date()
        connectedAt = Date()
        connectionHasPlayed = false
        let item = AVPlayerItem(url: streamURLs[streamIndex])
        // Keep as much as WFUV will send. Its server gives about 10 seconds up front, then
        // sends live audio only as fast as it plays, so the cushion can't grow beyond that.
        item.preferredForwardBufferDuration = 30
        // The Basic menu has nothing that moves with the music.
        if panelModel.look != .basic { panelModel.levels.attach(to: item) }
        player.replaceCurrentItem(with: item)
        player.play()
        render()
    }

    /// Runs every second and reconnects if the audio has stopped.
    ///
    /// A new connection comes with its own 10 seconds of audio, so once a stream has run dry,
    /// reconnecting gets the music back sooner than waiting for the old connection to refill.
    @objc private func checkStream() {
        guard wantsToPlay else { return }
        if player.timeControlStatus == .playing {
            notPlayingSince = nil
            connectionHasPlayed = true
            if Date().timeIntervalSince(connectedAt) > 30 { failedConnections = 0 }
            return
        }
        let since = notPlayingSince ?? Date()
        notPlayingSince = since
        let waited = Date().timeIntervalSince(since)

        if player.currentItem?.status == .failed {
            // Wait longer after each failure, so a station outage isn't met with constant retries.
            let pause = min(30, 2 * pow(2, Double(failedConnections)))
            if waited >= pause { reconnect(because: "connection failed") }
        } else if waited >= (connectionHasPlayed ? 4 : 15) {
            reconnect(because: connectionHasPlayed ? "ran out of audio" : "never started")
        }
    }

    /// The server closed the connection, or it broke. There's nothing to wait for.
    @objc private func streamEnded(_ notification: Notification) {
        DispatchQueue.main.async {
            // A connection that dies right away is left to checkStream, which waits before retrying.
            guard self.wantsToPlay, notification.object as? AVPlayerItem === self.player.currentItem,
                  Date().timeIntervalSince(self.connectedAt) > 10 else { return }
            self.reconnect(because: "connection closed")
        }
    }

    private func reconnect(because reason: String) {
        let lasted = Int(Date().timeIntervalSince(connectedAt))
        let stream = streamURLs[streamIndex].lastPathComponent
        let detail = player.currentItem?.error?.localizedDescription ?? "none"
        log.notice("Reconnecting: \(reason, privacy: .public), \(stream, privacy: .public) after \(lasted)s, error: \(detail, privacy: .public)")

        recentDrops = recentDrops.filter { Date().timeIntervalSince($0) < 300 } + [Date()]
        if !connectionHasPlayed {
            failedConnections += 1
            streamIndex = (streamIndex + 1) % streamURLs.count
        } else if recentDrops.count >= 3 {
            // Three drops in five minutes: use the website's stream, which needs half the data.
            streamIndex = 1
        }
        connect()
    }

    @objc private func didWake() {
        if wantsToPlay {
            play()
        }
    }

    // MARK: Now playing

    @objc private func fetchNowPlaying() {
        guard wantsToPlay else { return }
        // The same 15-second cache window WFUV's own player uses, to go easy on their site.
        let window = Int(Date().timeIntervalSince1970 / 15)
        guard let url = URL(string: "\(nowPlayingURL)?t=\(window)") else { return }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            let live = data.flatMap { try? JSONDecoder().decode(NowPlayingResponse.self, from: $0) }?.live
            DispatchQueue.main.async { self?.receive(live) }
        }.resume()
    }

    private func receive(_ live: NowPlayingResponse.Live?) {
        let previous = track
        if let live {
            lastFeedSuccess = Date()
            track = Track(live)
        } else if Date().timeIntervalSince(lastFeedSuccess) > 120 {
            // Better to show nothing than a song that ended minutes ago.
            track = Track()
        }
        if track != previous { lookUpOnSpotify() }
        render()
    }

    // MARK: Menu bar

    private func buildMenu() {
        menu.autoenablesItems = false
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        songRow.onOpen = { [weak self] in self?.open(.song) }
        artistRow.onOpen = { [weak self] in self?.open(.artist) }
        albumRow.onOpen = { [weak self] in self?.open(.album) }
        for (row, kind) in [(songRow, MusicLink.Kind.song), (artistRow, .artist), (albumRow, .album)] {
            row.onCopyLink = { [weak self, weak row] in
                self?.copyLink(kind) { row?.showLinkCopied() }
            }
        }
        songRow.onAction = { [weak self] in self?.saveOrFollow(.song) }
        artistRow.onAction = { [weak self] in self?.saveOrFollow(.artist) }
        albumRow.onAction = { [weak self] in self?.saveOrFollow(.album) }
        for (item, row) in [(songItem, songRow), (artistItem, artistRow), (albumItem, albumRow)] {
            item.view = row
            menu.addItem(item)
        }
        spotifyStatusItem.target = self
        menu.addItem(spotifyStatusItem)
        menu.addItem(.separator())
        playItem.target = self
        menu.addItem(playItem)
        menu.addItem(.separator())

        let lookMenu = NSMenu()
        for look in Look.allCases {
            let item = NSMenuItem(title: look.name, action: #selector(chooseLookItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = look.rawValue
            lookItems.append(item)
            lookMenu.addItem(item)
        }
        let lookItem = NSMenuItem(title: "Look", action: nil, keyEquivalent: "")
        lookItem.submenu = lookMenu
        menu.addItem(lookItem)

        let serviceMenu = NSMenu()
        for service in StreamingService.allCases {
            let item = NSMenuItem(title: service.name, action: #selector(chooseService(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = service.rawValue
            serviceItems.append(item)
            serviceMenu.addItem(item)
        }
        let clientIDItem = NSMenuItem(
            title: "Spotify Client ID…", action: #selector(enterClientID), keyEquivalent: "")
        clientIDItem.target = self
        serviceMenu.addItem(.separator())
        serviceMenu.addItem(clientIDItem)
        disconnectItem.target = self
        serviceMenu.autoenablesItems = false
        serviceMenu.addItem(disconnectItem)
        let serviceItem = NSMenuItem(title: "Streaming Service", action: nil, keyEquivalent: "")
        serviceItem.submenu = serviceMenu
        menu.addItem(serviceItem)
        menu.addItem(.separator())

        let support = NSMenuItem(title: "Support WFUV", action: #selector(openSupportPage), keyEquivalent: "")
        support.target = self
        support.toolTip = "Become a member or donate at wfuv.org"
        menu.addItem(support)
        menu.addItem(.separator())

        let about = NSMenuItem(title: "About WFUV Menu Bar", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        updateItem.target = self
        menu.addItem(updateItem)
        let quit = NSMenuItem(title: "Quit WFUV Menu Bar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)

        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        statusItem.button?.sendAction(on: .leftMouseDown)
        panelModel.actions = self
        statusItem.autosaveName = "WFUV"
        NSApp.mainMenu = makeEditMenu()
    }

    /// Never visible, but without an Edit menu, Command-V doesn't work in the Client ID box.
    private func makeEditMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.addItem(editItem)
        return main
    }

    @objc func openSupportPage() {
        closeDropdown()
        NSWorkspace.shared.open(supportURL)
    }

    @objc func showAbout() {
        let credits = NSMutableAttributedString(
            string: "An unofficial player made by a WFUV listener. Not affiliated with WFUV, "
                + "Fordham University, Spotify or Apple.\n\n",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        credits.append(NSAttributedString(
            string: "Website and updates",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .link: websiteURL]))
        comeForward()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    private func render() {
        let isPlaying = wantsToPlay && player.timeControlStatus == .playing
        let summary = track.summary

        let barText: String
        if let flashText {
            barText = flashText
        } else if !wantsToPlay {
            barText = ""
        } else if !isPlaying {
            barText = "Connecting…"
        } else {
            barText = summary
        }

        if let button = statusItem.button {
            button.image = wantsToPlay ? playingLogo : pausedLogo
            button.imagePosition = barText.isEmpty ? .imageOnly : .imageLeading
            button.title = barText.isEmpty ? "" : " " + shortened(barText)
            button.toolTip = wantsToPlay && !summary.isEmpty ? summary : "WFUV 90.7"
        }

        let showsSong = isPlaying && !summary.isEmpty && !track.isAnnouncement
        if !wantsToPlay {
            headerItem.title = "Paused"
        } else if !isPlaying {
            headerItem.title = "Connecting…"
        } else {
            headerItem.title = summary.isEmpty ? "WFUV 90.7" : summary
        }
        headerItem.isHidden = showsSong
        fillRows(visible: showsSong)
        renderSpotifyStatus(visible: showsSong)
        playItem.title = wantsToPlay ? "Pause" : "Play"
        fillPanel(showsSong: showsSong)

        updateSystemNowPlaying()
    }

    /// Hands the designed looks the same text and buttons the menu just got.
    private func fillPanel(showsSong: Bool) {
        let model = panelModel
        model.message = headerItem.title
        model.song = track.title
        model.artist = track.artist
        model.album = albumToShow
        model.showsSong = showsSong
        model.saves = saveActions
        model.service = service
        model.spotifyMessage = spotifyStatusItem.isHidden ? nil : spotifyStatusItem.title
        model.isSpotifyConnected = spotify.isConnected
        model.updateTitle = updateItem.title
        model.isUpdating = isUpdating
        model.setPhase(!wantsToPlay ? .paused : player.timeControlStatus == .playing ? .playing : .connecting)
    }

    /// Which rows can be saved or followed, and whether they already are.
    private var saveActions: [MusicLink.Kind: SongRowView.Action] {
        guard service == .spotify, spotify.isConnected, let match = spotifyMatch else { return [:] }
        var actions: [MusicLink.Kind: SongRowView.Action] = [
            .song: .add(isSaved: savedURIs.contains(match.uri)),
            .artist: .follow(isFollowing: savedURIs.contains(match.artistURI)),
        ]
        if let albumURI { actions[.album] = .add(isSaved: savedURIs.contains(albumURI)) }
        return actions
    }

    private func fillRows(visible: Bool) {
        let actions = saveActions
        songRow.update(label: "Song", value: track.title, action: actions[.song] ?? .none, serviceName: service.name)
        artistRow.update(label: "Artist", value: track.artist, action: actions[.artist] ?? .none, serviceName: service.name)
        albumRow.update(label: "Album", value: albumToShow, action: actions[.album] ?? .none, serviceName: service.name)

        let rows = [songRow, artistRow, albumRow]
        let width = max(300, rows.map { $0.idealWidth }.max() ?? 0)
        for row in rows where row.frame.width != width {
            row.setFrameSize(NSSize(width: width, height: row.frame.height))
        }
        for item in [songItem, artistItem, albumItem] {
            item.isHidden = !visible
        }
    }

    private func shortened(_ text: String) -> String {
        guard text.count > maxMenuBarCharacters else { return text }
        return text.prefix(maxMenuBarCharacters - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: Keyboard play/pause key and Control Center

    private func setUpMediaKeys() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.togglePlay() }
            return .success
        }
    }

    private func updateSystemNowPlaying() {
        // Until WFUV has played, leave Control Center and the play key to other music apps.
        guard hasPlayed else { return }
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: track.title.isEmpty ? "WFUV 90.7" : track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPNowPlayingInfoPropertyIsLiveStream: true,
        ]
        center.playbackState = wantsToPlay ? .playing : .paused
    }
}

@main
enum WFUVApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
