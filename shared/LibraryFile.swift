import Foundation

struct LibraryFile: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let size: Int64
    let type: String
    let modified: Date
    /// When a picture was chosen for this file, or nil when the app picks a frame itself.
    let thumbnail: Date?

    var isVideo: Bool { type.hasPrefix("video/") }
    var isImage: Bool { type.hasPrefix("image/") }
    var isAudio: Bool { type.hasPrefix("audio/") }
    var isPlayable: Bool { isVideo || isAudio }
    var format: String { (name as NSString).pathExtension.uppercased() }
    var formattedSize: String { size.formatted(.byteCount(style: .file)) }
    /// Containers Apple's player cannot open, so the app never spends a download finding out.
    var needsMPV: Bool { ["MKV", "WEBM", "AVI", "FLV", "WMV", "OGV", "OGG"].contains(format) }
    var icon: String { isVideo ? "film" : isImage ? "photo" : isAudio ? "waveform" : "doc" }
    var title: String { isVideo ? Self.movieTitle(name) : (name as NSString).deletingPathExtension }

    /// "The.Long.Night.2024.1080p.WEB-DL.mkv" reads "The Long Night". A name without release tags keeps every word.
    static func movieTitle(_ name: String) -> String {
        let stem = (name as NSString).deletingPathExtension
        var words = stem.replacing(/^www\.\S+\s*-\s*/.ignoresCase(), with: "")
            .replacing(/[._]+/, with: " ")
        let tag = /\b(2160p|1080p|720p|480p|4k|uhd|web[ -]?dl|web[ -]?rip|blu[ -]?ray|b[dr]rip|hdrip|dvdrip|[xh] ?26[45]|hevc)\b/.ignoresCase()
        if let found = words.firstMatch(of: tag) {
            words = String(words[..<found.range.lowerBound])
            if let year = words.matches(of: /\b(19|20)\d{2}\b/).last, year.range.lowerBound > words.startIndex {
                words = String(words[..<year.range.lowerBound])
            }
        }
        let title = words.trimmingCharacters(in: CharacterSet(charactersIn: " -([{"))
        return title.isEmpty ? stem : title
    }
}
