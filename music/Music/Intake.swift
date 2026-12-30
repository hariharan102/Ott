import AVFoundation
import UniformTypeIdentifiers

/// Reads what music files say about themselves.
enum Intake {
    static let kinds = ["mp3", "m4a", "aac", "flac", "wav", "aif", "aiff"]
    static let types: [UTType] = kinds.compactMap { UTType(filenameExtension: $0) }
    static let folder = URL.temporaryDirectory.appending(path: "Incoming")

    static func read(_ urls: [URL], each: @MainActor (Int) -> Void = { _ in }) async -> [Incoming] {
        var found: [Incoming] = []
        for (at, url) in urls.enumerated() where kinds.contains(url.pathExtension.lowercased()) {
            await each(at)
            // The original can only be read for a moment, so a copy waits in its place.
            guard let copy = try? copied(url) else { continue }
            if let song = await describe(copy) { found.append(song) } else { discard(copy) }
        }
        return found
    }

    private static func copied(_ url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let own = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        let target = own.appending(path: url.lastPathComponent)
        // Asked for politely, so a song that is still only in iCloud is fetched first.
        var refused: NSError?, failed: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &refused) { place in
            do { try FileManager.default.copyItem(at: place, to: target) } catch { failed = error }
        }
        if let problem = refused ?? failed { try? FileManager.default.removeItem(at: own); throw problem }
        // The picker's own copy has done its work. An original is never touched.
        if url.deletingLastPathComponent().lastPathComponent.hasSuffix("-Inbox") { try? FileManager.default.removeItem(at: url) }
        return target
    }

    static func discard(_ url: URL) {
        let own = url.deletingLastPathComponent()
        if own.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL { try? FileManager.default.removeItem(at: own) }
    }

    static func clearLeftovers() { try? FileManager.default.removeItem(at: folder) }

    private static func describe(_ url: URL) async -> Incoming? {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard (try? await asset.load(.isPlayable)) == true, let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0 else { return nil }
        var about = About(seconds: length), cover: Data?
        var items = (try? await asset.load(.metadata)) ?? []
        items += (try? await asset.load(.commonMetadata)) ?? []
        for item in items {
            let key = item.commonKey?.rawValue ?? "", name = (item.identifier?.rawValue ?? "").lowercased()
            if key == AVMetadataKey.commonKeyArtwork.rawValue || name.hasSuffix("metadata_block_picture") {
                if cover == nil, let data = try? await item.load(.dataValue) { cover = CoverStore.jpeg(from: data) }
                continue
            }
            guard let text = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                // iTunes keeps the track number as four small numbers.
                if name.hasSuffix("trkn"), let data = try? await item.load(.dataValue), data.count >= 4 { about.track = Int(data[data.startIndex + 2]) << 8 + Int(data[data.startIndex + 3]) }
                continue
            }
            if key == "title" || name.hasSuffix("/title") { about.title = about.title ?? text }
            else if key == "artist" || name.hasSuffix("/artist") { about.artist = about.artist ?? text }
            else if key == "albumName" || name.hasSuffix("/album") { about.album = about.album ?? text }
            else if name.hasSuffix("/trck") || name.hasSuffix("tracknumber") { about.track = about.track ?? leading(text) }
            else if ["/tdrc", "/tyer", "/date", "%a9day"].contains(where: name.hasSuffix) || key == "creationDate" { about.year = about.year ?? year(text) }
        }
        if cover == nil, url.pathExtension.lowercased() == "flac" { cover = flacCover(url).flatMap(CoverStore.jpeg(from:)) }
        let guess = named((url.lastPathComponent as NSString).deletingPathExtension)
        if about.title == nil { about.title = guess.title; about.artist = about.artist ?? guess.artist; about.track = about.track ?? guess.track }
        return Incoming(url: url, about: about, cover: cover)
    }

    /// Apple reads a FLAC file's words but not its picture, which lies in a block of its own near the start.
    private static func flacCover(_ url: URL) -> Data? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        func bytes(_ count: Int) -> Data? { (try? file.read(upToCount: count)).flatMap { $0.count == count ? $0 : nil } }
        func number(_ data: Data) -> Int { data.reduce(0) { $0 << 8 | Int($1) } }
        guard bytes(4) == Data("fLaC".utf8) else { return nil }
        while let head = bytes(4) {
            let kind = head[0] & 0x7f, length = number(head.dropFirst())
            if kind == 6, let block = bytes(length) {
                var at = 4
                func next(_ count: Int) -> Data? { guard count >= 0, at + count <= block.count else { return nil }; defer { at += count }; return block.subdata(in: at..<at + count) }
                guard let type = next(4), next(number(type)) != nil, let words = next(4), next(number(words)) != nil, next(16) != nil, let size = next(4) else { return nil }
                return next(number(size))
            }
            if head[0] & 0x80 != 0 { return nil }
            if kind != 6 { try? file.seek(toOffset: (try? file.offset()).map { $0 + UInt64(length) } ?? 0) }
        }
        return nil
    }

    /// "3/12" is track 3.
    static func leading(_ text: String) -> Int? { Int(text.prefix { $0.isNumber }).flatMap { $0 > 0 ? $0 : nil } }
    static func year(_ text: String) -> Int? { text.firstMatch(of: /(19|20)\d{2}/).flatMap { Int($0.0) } }

    /// A file without tags usually still says "03 - Artist - Title".
    static func named(_ stem: String) -> About {
        var about = About(), rest = stem.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        if let number = rest.firstMatch(of: /^(\d{1,2})(\s*[.\-]\s*|\s+)(?=\S)/) { about.track = Int(number.1); rest = String(rest[number.range.upperBound...]) }
        let parts = rest.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if parts.count > 1 { about.artist = parts[0]; about.title = parts.dropFirst().joined(separator: " - ") } else { about.title = rest.isEmpty ? stem : rest }
        return about
    }
}
