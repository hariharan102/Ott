import AVFoundation
import ImageIO
import UniformTypeIdentifiers

struct Artwork: @unchecked Sendable {
    let image: CGImage
    let duration: Double?
}

/// Frames from movies and small copies of photos, kept on disk so each original is read from B2 only once.
actor ArtworkStore {
    private let api: any LibraryService
    private let folder = URL.cachesDirectory.appending(path: "\(Bundle.main.bundleIdentifier!)/Artwork")
    private let memory = NSCache<NSString, Box>()
    private var pending: [String: Task<Artwork?, Never>] = [:]
    private var active = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private final class Box { let value: Artwork; init(_ value: Artwork) { self.value = value } }

    init(api: any LibraryService) {
        self.api = api
        memory.countLimit = 200
        #if os(iOS)
        memory.totalCostLimit = 200_000_000  // bytes of pixels: a phone has far less to spare than a Mac
        #endif
    }

    func artwork(for file: LibraryFile) async -> Artwork? {
        let key = Self.key(file)
        if let hit = memory.object(forKey: key as NSString) { return hit.value }
        if let task = pending[key] { return await task.value }
        let task = Task { await load(file) }
        pending[key] = task
        let result = await task.value
        pending[key] = nil
        if let result { memory.setObject(Box(result), forKey: key as NSString, cost: result.image.bytesPerRow * result.image.height) }
        return result
    }

    /// A newly chosen thumbnail gets a new key, so the old picture is never shown for it.
    private static func key(_ file: LibraryFile) -> String {
        file.id + (file.thumbnail.map { "-\(Int($0.timeIntervalSince1970 * 1000))" } ?? "")
    }

    func forget(_ file: LibraryFile) {
        memory.removeObject(forKey: Self.key(file) as NSString)
        for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where item.lastPathComponent.hasPrefix(file.id) { try? FileManager.default.removeItem(at: item) }
    }

    func clear() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
    }

    private func load(_ file: LibraryFile) async -> Artwork? {
        guard file.thumbnail != nil || file.isImage || (file.isVideo && !file.needsMPV) else { return nil }
        let cached = folder.appending(path: Self.key(file) + ".jpg"), length = folder.appending(path: file.id + ".seconds")
        if let data = try? Data(contentsOf: cached), let image = Self.decode(data, limit: 1920) {
            return Artwork(image: image, duration: (try? String(contentsOf: length, encoding: .utf8)).flatMap(Double.init))
        }
        await enter()
        defer { leave() }
        let result: Artwork?
        if file.thumbnail != nil {
            let image = (try? await api.thumbnail(for: file.id)).flatMap { Self.decode($0, limit: 1920) }
            result = image.map { Artwork(image: $0, duration: (try? String(contentsOf: length, encoding: .utf8)).flatMap(Double.init)) }
        } else {
            result = file.isImage ? await photo(file) : await frame(file)
        }
        guard let result else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Self.jpeg(result.image)?.write(to: cached)
        if let duration = result.duration { try? String(duration).write(to: length, atomically: true, encoding: .utf8) }
        return result
    }

    private func photo(_ file: LibraryFile) async -> Artwork? {
        guard let data = try? await api.data(file), let image = Self.decode(data, limit: 900) else { return nil }
        return Artwork(image: image, duration: nil)
    }

    /// A frame a tenth of the way in: past the logos, before anything is given away.
    private func frame(_ file: LibraryFile) async -> Artwork? {
        guard let asset = try? await api.source(file).asset, let length = try? await asset.load(.duration).seconds, length.isFinite else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1920, height: 1920)
        let time = CMTime(seconds: min(length * 0.1, 300), preferredTimescale: 600)
        guard let image = try? await generator.image(at: time).image else { return nil }
        return Artwork(image: image, duration: length)
    }

    // Three originals at a time.
    private func enter() async {
        if active < 3 { active += 1 } else { await withCheckedContinuation { waiting.append($0) } }
    }
    private func leave() {
        if waiting.isEmpty { active -= 1 } else { waiting.removeFirst().resume() }
    }

    /// Any picture this device can read, as a JPEG small enough to keep beside the film.
    static func thumbnailData(from url: URL) -> Data? {
        (try? Data(contentsOf: url)).flatMap(thumbnailData(from:))
    }
    static func thumbnailData(from data: Data) -> Data? { decode(data, limit: 1920).flatMap(jpeg) }

    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    static func decode(_ data: Data, limit: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
        ] as CFDictionary)
    }
}
