import Foundation

/// The lines of an .srt or .vtt file.
struct Subtitles: Equatable {
    struct Cue: Equatable { let start: Double, end: Double, text: String }
    let cues: [Cue]

    init?(data: Data) {
        var decoded: NSString?
        if let text = String(data: data, encoding: .utf8) { decoded = text as NSString }
        else { _ = NSString.stringEncoding(for: data, encodingOptions: nil, convertedString: &decoded, usedLossyConversion: nil) }
        guard let decoded else { return nil }
        self.init(text: decoded as String)
    }

    init?(text: String) {
        let lines = text.replacing("\u{FEFF}", with: "").replacing("\r\n", with: "\n").replacing("\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var found: [Cue] = []
        var at = 0
        while at < lines.count {
            let times = lines[at].components(separatedBy: "-->")
            at += 1
            guard times.count == 2, let start = Self.seconds(times[0]), let end = Self.seconds(times[1]) else { continue }
            var words: [String] = []
            while at < lines.count, !lines[at].trimmingCharacters(in: .whitespaces).isEmpty { words.append(lines[at]); at += 1 }
            let body = words.joined(separator: "\n").replacing(/<[^>]*>|\{\\[^}]*\}/, with: "")
                .replacing("&amp;", with: "&").replacing("&lt;", with: "<").replacing("&gt;", with: ">")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty, end > start { found.append(Cue(start: start, end: end, text: body)) }
        }
        guard !found.isEmpty else { return nil }
        cues = found.sorted { $0.start < $1.start }
    }

    func text(at time: Double) -> String? {
        let now = cues.filter { $0.start <= time && time < $0.end }
        return now.isEmpty ? nil : now.map(\.text).joined(separator: "\n")
    }

    /// "01:02:03,450", "02:03.450", with anything a VTT puts after it.
    private static func seconds(_ text: String) -> Double? {
        guard let first = text.split(whereSeparator: \.isWhitespace).first else { return nil }
        let parts = first.replacing(",", with: ".").split(separator: ":").map { Double($0) }
        guard (2...3).contains(parts.count), !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1! }
    }

    // One added file per film, kept on this device.
    static func stored(for id: String) -> URL {
        URL.applicationSupportDirectory.appending(path: "\(Bundle.main.bundleIdentifier!)/Subtitles/\(id).txt")
    }
}
