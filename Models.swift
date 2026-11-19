import Foundation

enum MusicSource: String, Codable, CaseIterable, Identifiable {
    case youtubeMusic = "YouTube Music"
    case spotify = "Spotify"
    case audius = "Audius"
    case jamendo = "Jamendo"
    case archive = "Archive"

    var id: String { rawValue }

    var badgeTitle: String {
        switch self {
        case .youtubeMusic: return "YT Music"
        case .spotify: return "Spotify"
        case .audius: return "Audius"
        case .jamendo: return "Jamendo"
        case .archive: return "Archive"
        }
    }
}

struct SongTrack: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artist: String
    let album: String?
    let duration: TimeInterval?
    let artworkURL: URL?
    let streamURL: URL?
    let previewURL: URL?
    let externalURL: URL?
    let source: MusicSource
    let isTrending: Bool

    var playableURL: URL? {
        streamURL ?? previewURL
    }
}
