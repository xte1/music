import Foundation

enum CatalogError: LocalizedError {
    case missingAPIKey(String)
    case invalidEndpoint
    case decodingFailed
    case noPlayableStream

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "إعدادات الربط لـ \(provider) غير مكتملة."
        case .invalidEndpoint:
            return "رابط الخدمة غير صالح."
        case .decodingFailed:
            return "تعذر قراءة بيانات الأغاني القادمة من المصدر."
        case .noPlayableStream:
            return "هذا المصدر لا يوفر بثاً صوتياً مباشراً داخل المشغل."
        }
    }
}

struct CatalogConfig {
    // يمكنك تمرير هذه القيم عبر Info.plist أو متغيرات البيئة أو Cloudflare Worker / Proxy
    static var spotifyClientID: String = ProcessInfo.processInfo.environment["SPOTIFY_CLIENT_ID"] ?? ""
    static var spotifyClientSecret: String = ProcessInfo.processInfo.environment["SPOTIFY_CLIENT_SECRET"] ?? ""
    static var youTubeAPIKey: String = ProcessInfo.processInfo.environment["YOUTUBE_API_KEY"] ?? ""
    // اختياري: نقطة نهاية وسيطة (مثل Cloudflare Worker) لإرجاع روابط صوتية أو قوائم Trending جاهزة
    static var customBridgeBaseURL: String = ProcessInfo.processInfo.environment["MUSIC_BRIDGE_URL"] ?? ""
}

protocol MusicCatalogProvider {
    var source: MusicSource { get }
    func fetchTrending(limit: Int) async throws -> [SongTrack]
    func search(query: String, limit: Int) async throws -> [SongTrack]
}

// MARK: - YouTube Music Provider (عبر YouTube Data API v3 أو Bridge Endpoint)
final class YouTubeMusicProvider: MusicCatalogProvider {
    let source: MusicSource = .youtubeMusic
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchTrending(limit: Int = 20) async throws -> [SongTrack] {
        if let bridge = customTrendingURL(provider: "ytmusic", limit: limit) {
            return try await fetchTracksFromBridge(url: bridge, fallbackTrending: true)
        }

        guard !CatalogConfig.youTubeAPIKey.isEmpty else {
            throw CatalogError.missingAPIKey("YouTube Music")
        }

        var components = URLComponents(string: "https://www.googleapis.com/youtube/v3/videos")
        components?.queryItems = [
            URLQueryItem(name: "part", value: "snippet,contentDetails"),
            URLQueryItem(name: "chart", value: "mostPopular"),
            URLQueryItem(name: "videoCategoryId", value: "10"), // Music category
            URLQueryItem(name: "maxResults", value: "\(min(limit, 50))"),
            URLQueryItem(name: "key", value: CatalogConfig.youTubeAPIKey)
        ]

        guard let url = components?.url else { throw CatalogError.invalidEndpoint }
        let (data, _) = try await session.data(from: url)
        let decoded = try JSONDecoder().decode(YouTubeVideoListResponse.self, from: data)

        return decoded.items.map { item in
            let watchURL = URL(string: "https://music.youtube.com/watch?v=\(item.id)")
            let thumb = URL(string: item.snippet.thumbnails.high?.url ?? item.snippet.thumbnails.medium?.url ?? "")
            return SongTrack(
                id: "ytm_\(item.id)",
                title: item.snippet.title,
                artist: item.snippet.channelTitle,
                album: nil,
                duration: ISO8601DurationParser.seconds(from: item.contentDetails?.duration),
                artworkURL: thumb,
                streamURL: nil,
                previewURL: nil,
                externalURL: watchURL,
                source: .youtubeMusic,
                isTrending: true
            )
        }
    }

    func search(query: String, limit: Int = 20) async throws -> [SongTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if let bridge = customSearchURL(provider: "ytmusic", query: trimmed, limit: limit) {
            return try await fetchTracksFromBridge(url: bridge, fallbackTrending: false)
        }

        guard !CatalogConfig.youTubeAPIKey.isEmpty else {
            throw CatalogError.missingAPIKey("YouTube Music")
        }

        var components = URLComponents(string: "https://www.googleapis.com/youtube/v3/search")
        components?.queryItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "q", value: "\(trimmed) official audio"),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "videoCategoryId", value: "10"),
            URLQueryItem(name: "maxResults", value: "\(min(limit, 50))"),
            URLQueryItem(name: "key", value: CatalogConfig.youTubeAPIKey)
        ]

        guard let url = components?.url else { throw CatalogError.invalidEndpoint }
        let (data, _) = try await session.data(from: url)
        let decoded = try JSONDecoder().decode(YouTubeSearchListResponse.self, from: data)

        return decoded.items.compactMap { item in
            guard let videoId = item.id.videoId else { return nil }
            let watchURL = URL(string: "https://music.youtube.com/watch?v=\(videoId)")
            let thumb = URL(string: item.snippet.thumbnails.high?.url ?? item.snippet.thumbnails.medium?.url ?? "")
            return SongTrack(
                id: "ytm_\(videoId)",
                title: item.snippet.title,
                artist: item.snippet.channelTitle,
                album: nil,
                duration: nil,
                artworkURL: thumb,
                streamURL: nil,
                previewURL: nil,
                externalURL: watchURL,
                source: .youtubeMusic,
                isTrending: false
            )
        }
    }

    private func customTrendingURL(provider: String, limit: Int) -> URL? {
        guard !CatalogConfig.customBridgeBaseURL.isEmpty else { return nil }
        var comps = URLComponents(string: "\(CatalogConfig.customBridgeBaseURL)/trending")
        comps?.queryItems = [
            URLQueryItem(name: "provider", value: provider),
            URLQueryItem(name: "limit", value: "\(limit)")
        ]
        return comps?.url
    }

    private func customSearchURL(provider: String, query: String, limit: Int) -> URL? {
        guard !CatalogConfig.customBridgeBaseURL.isEmpty else { return nil }
        var comps = URLComponents(string: "\(CatalogConfig.customBridgeBaseURL)/search")
        comps?.queryItems = [
            URLQueryItem(name: "provider", value: provider),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "\(limit)")
        ]
        return comps?.url
    }

    private func fetchTracksFromBridge(url: URL, fallbackTrending: Bool) async throws -> [SongTrack] {
        let (data, _) = try await session.data(from: url)
        let items = try JSONDecoder().decode([BridgeTrackDTO].self, from: data)
        return items.map { dto in
            SongTrack(
                id: dto.id,
                title: dto.title,
                artist: dto.artist,
                album: dto.album,
                duration: dto.duration,
                artworkURL: dto.artworkURL.flatMap(URL.init(string:)),
                streamURL: dto.streamURL.flatMap(URL.init(string:)),
                previewURL: dto.previewURL.flatMap(URL.init(string:)),
                externalURL: dto.externalURL.flatMap(URL.init(string:)),
                source: dto.source ?? .youtubeMusic,
                isTrending: dto.isTrending ?? fallbackTrending
            )
        }
    }
}

// MARK: - Spotify Provider (Client Credentials Flow + Search & Featured/Charts)
final class SpotifyProvider: MusicCatalogProvider {
    let source: MusicSource = .spotify
    private let session: URLSession
    private var cachedToken: String?
    private var tokenExpiry: Date?

    init(session: URLSession = .shared) {
        self.session = session
    }

    private func accessToken() async throws -> String {
        if let token = cachedToken, let expiry = tokenExpiry, Date() < expiry {
            return token
        }

        guard !CatalogConfig.spotifyClientID.isEmpty,
              !CatalogConfig.spotifyClientSecret.isEmpty,
              let url = URL(string: "https://accounts.spotify.com/api/token") else {
            throw CatalogError.missingAPIKey("Spotify")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let credentials = "\(CatalogConfig.spotifyClientID):\(CatalogConfig.spotifyClientSecret)"
        let encoded = Data(credentials.utf8).base64EncodedString()
        request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
        request.httpBody = "grant_type=client_credentials".data(using: .utf8)

        let (data, _) = try await session.data(for: request)
        let tokenResp = try JSONDecoder().decode(SpotifyTokenResponse.self, from: data)
        cachedToken = tokenResp.accessToken
        tokenExpiry = Date().addingTimeInterval(TimeInterval(max(tokenResp.expiresIn - 30, 60)))
        return tokenResp.accessToken
    }

    func fetchTrending(limit: Int = 20) async throws -> [SongTrack] {
        // جلب أغاني رائجة عبر البحث عن أشهر المقاطع أو قائمة عالمية
        return try await search(query: "top hits 2026", limit: limit).map { track in
            SongTrack(
                id: track.id,
                title: track.title,
                artist: track.artist,
                album: track.album,
                duration: track.duration,
                artworkURL: track.artworkURL,
                streamURL: track.streamURL,
                previewURL: track.previewURL,
                externalURL: track.externalURL,
                source: .spotify,
                isTrending: true
            )
        }
    }

    func search(query: String, limit: Int = 20) async throws -> [SongTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let token = try await accessToken()
        var components = URLComponents(string: "https://api.spotify.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "type", value: "track"),
            URLQueryItem(name: "limit", value: "\(min(limit, 50))")
        ]

        guard let url = components?.url else { throw CatalogError.invalidEndpoint }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, _) = try await session.data(for: request)
        let decoded = try JSONDecoder().decode(SpotifySearchResponse.self, from: data)

        return decoded.tracks.items.map { item in
            let artistName = item.artists.map(\.name).joined(separator: ", ")
            let artwork = item.album.images.first?.url
            let preview = item.previewUrl.flatMap(URL.init(string:))
            let external = item.externalUrls.spotify.flatMap(URL.init(string:))

            return SongTrack(
                id: "sp_\(item.id)",
                title: item.name,
                artist: artistName.isEmpty ? "Unknown Artist" : artistName,
                album: item.album.name,
                duration: TimeInterval(item.durationMs) / 1000.0,
                artworkURL: artwork,
                streamURL: nil,
                previewURL: preview,
                externalURL: external,
                source: .spotify,
                isTrending: false
            )
        }
    }
}

// MARK: - Unified Catalog Manager (Trending + Multi-Source Search)
@MainActor
final class CatalogManager: ObservableObject {
    @Published var selectedSource: MusicSource = .youtubeMusic
    @Published var trendingTracks: [SongTrack] = []
    @Published var searchResults: [SongTrack] = []
    @Published var isLoadingTrending: Bool = false
    @Published var isSearching: Bool = false
    @Published var errorMessage: String?

    private let providers: [MusicSource: MusicCatalogProvider]

    init(providers: [MusicSource: MusicCatalogProvider]? = nil) {
        if let custom = providers {
            self.providers = custom
        } else {
            self.providers = [
                .youtubeMusic: YouTubeMusicProvider(),
                .spotify: SpotifyProvider()
            ]
        }
    }

    func loadTrending() async {
        isLoadingTrending = true
        errorMessage = nil
        defer { isLoadingTrending = false }

        do {
            if let provider = providers[selectedSource] {
                trendingTracks = try await provider.fetchTrending(limit: 20)
            } else {
                trendingTracks = []
            }
        } catch {
            errorMessage = error.localizedDescription
            trendingTracks = []
        }
    }

    func performSearch(query: String) async {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            searchResults = []
            return
        }

        isSearching = true
        errorMessage = nil
        defer { isSearching = false }

        do {
            if let provider = providers[selectedSource] {
                searchResults = try await provider.search(query: cleaned, limit: 25)
            } else {
                searchResults = []
            }
        } catch {
            errorMessage = error.localizedDescription
            searchResults = []
        }
    }
}

// MARK: - DTOs & Helpers
private struct BridgeTrackDTO: Decodable {
    let id: String
    let title: String
    let artist: String
    let album: String?
    let duration: TimeInterval?
    let artworkURL: String?
    let streamURL: String?
    let previewURL: String?
    let externalURL: String?
    let source: MusicSource?
    let isTrending: Bool?
}

private struct YouTubeVideoListResponse: Decodable {
    let items: [YouTubeVideoItem]
}

private struct YouTubeVideoItem: Decodable {
    let id: String
    let snippet: YouTubeSnippet
    let contentDetails: YouTubeContentDetails?
}

private struct YouTubeSearchListResponse: Decodable {
    let items: [YouTubeSearchItem]
}

private struct YouTubeSearchItem: Decodable {
    let id: YouTubeSearchID
    let snippet: YouTubeSnippet
}

private struct YouTubeSearchID: Decodable {
    let videoId: String?
}

private struct YouTubeSnippet: Decodable {
    let title: String
    let channelTitle: String
    let thumbnails: YouTubeThumbnails
}

private struct YouTubeThumbnails: Decodable {
    let high: YouTubeThumbnail?
    let medium: YouTubeThumbnail?
}

private struct YouTubeThumbnail: Decodable {
    let url: String
}

private struct YouTubeContentDetails: Decodable {
    let duration: String?
}

private struct SpotifyTokenResponse: Decodable {
    let accessToken: String
    let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
    }
}

private struct SpotifySearchResponse: Decodable {
    let tracks: SpotifyTrackPage
}

private struct SpotifyTrackPage: Decodable {
    let items: [SpotifyTrackItem]
}

private struct SpotifyTrackItem: Decodable {
    let id: String
    let name: String
    let durationMs: Int
    let previewUrl: String?
    let album: SpotifyAlbum
    let artists: [SpotifyArtist]
    let externalUrls: SpotifyExternalURLs

    enum CodingKeys: String, CodingKey {
        case id, name, album, artists
        case durationMs = "duration_ms"
        case previewUrl = "preview_url"
        case externalUrls = "external_urls"
    }
}

private struct SpotifyAlbum: Decodable {
    let name: String
    let images: [SpotifyImage]
}

private struct SpotifyImage: Decodable {
    let url: URL
}

private struct SpotifyArtist: Decodable {
    let name: String
}

private struct SpotifyExternalURLs: Decodable {
    let spotify: String?
}

private enum ISO8601DurationParser {
    static func seconds(from duration: String?) -> TimeInterval? {
        guard let duration, duration.hasPrefix("PT") else { return nil }
        var total: TimeInterval = 0
        var numberBuffer = ""
        for ch in duration.dropFirst(2) {
            if ch.isNumber {
                numberBuffer.append(ch)
            } else {
                let val = Double(numberBuffer) ?? 0
                switch ch {
                case "H": total += val * 3600
                case "M": total += val * 60
                case "S": total += val
                default: break
                }
                numberBuffer = ""
            }
        }
        return total > 0 ? total : nil
    }
}
