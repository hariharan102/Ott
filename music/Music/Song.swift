import Foundation

/// What is known about a song, read from its file and changed by hand where that was wrong.
struct About: Codable, Hashable {
    var title: String?
    var artist: String?
    var album: String?
    var track: Int?
    var year: Int?
    var seconds: Double?
}

struct Song: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let size: Int64
    let modified: Date
    /// When the cover was last changed, or nil when there is none.
    let thumbnail: Date?
    let cover: URL?
    let song: About?

    var title: String { song?.title ?? (name as NSString).deletingPathExtension }
    var artist: String { song?.artist ?? "Unknown artist" }
    var seconds: Double? { song?.seconds }
    var length: String { seconds.map(Self.clock) ?? "" }
    var about: About { song ?? About(title: title) }

    static func clock(_ seconds: Double) -> String {
        Duration.seconds(max(seconds.isFinite ? seconds : 0, 0)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// Songs that belong together, in the order they are meant to be heard.
struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let year: Int?
    let songs: [Song]
    var cover: Song { songs.first { $0.cover != nil } ?? songs[0] }
    var added: Date { songs.map(\.modified).max() ?? .distantPast }
    var count: String { songs.count == 1 ? "1 song" : "\(songs.count) songs" }

    /// Newest first. A song without an album goes with its artist's other loose songs.
    static func group(_ songs: [Song]) -> [Album] {
        Dictionary(grouping: songs) { song in
            song.song?.album.map { "album " + $0.lowercased() } ?? "loose " + song.artist.lowercased()
        }.map { id, songs in
            let songs = songs.sorted { ($0.song?.track ?? .max, $0.title) < ($1.song?.track ?? .max, $1.title) }
            let artists = Set(songs.map(\.artist))
            return Album(id: id, title: songs[0].song?.album ?? "Singles", artist: artists.count == 1 ? songs[0].artist : "Various artists",
                         year: songs.compactMap(\.song?.year).max(), songs: songs)
        }.sorted { ($0.added, $0.id) > ($1.added, $1.id) }
    }
}

struct Artist: Identifiable, Hashable {
    let name: String
    let albums: [Album]
    let songs: [Song]
    var id: String { name.lowercased() }

    /// Whoever has the most songs first.
    static func group(_ songs: [Song], albums: [Album]) -> [Artist] {
        Dictionary(grouping: songs.filter { $0.song?.artist != nil }) { $0.artist.lowercased() }.values.map { own in
            let ids = Set(own.map(\.id))
            let albums = albums.filter { $0.songs.contains { ids.contains($0.id) } }
            return Artist(name: own[0].artist, albums: albums, songs: albums.flatMap(\.songs).filter { ids.contains($0.id) })
        }.sorted { ($1.songs.count, $0.name) < ($0.songs.count, $1.name) }
    }
}
