import SwiftUI

/// Covers, kept on this iPhone so each is fetched once.
actor CoverStore {
    private let api: CloudAPI?
    private let folder = URL.cachesDirectory.appending(path: "Covers")
    private let memory = NSCache<NSString, UIImage>()
    private var pending: [String: Task<UIImage?, Never>] = [:]

    init(api: CloudAPI?) {
        self.api = api
        memory.totalCostLimit = 120_000_000
    }

    func image(for song: Song) async -> UIImage? {
        guard let url = song.cover, let changed = song.thumbnail else { return nil }
        // A new cover gets a new key, so the old one is never shown for it.
        let key = "\(song.id)-\(Int(changed.timeIntervalSince1970 * 1000))"
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let task = pending[key] { return await task.value }
        let task = Task { () -> UIImage? in
            let file = folder.appending(path: key + ".jpg")
            if let image = UIImage(contentsOfFile: file.path)?.preparingForDisplay() { return image }
            guard let data = try? await api?.fetch(url), let image = UIImage(data: data) else { return nil }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return image.preparingForDisplay()
        }
        pending[key] = task
        let image = await task.value
        pending[key] = nil
        if let image { memory.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * 4)) }
        return image
    }

    func clear() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
    }

    /// Any picture this iPhone can read, square and small enough to keep beside a song.
    static func jpeg(from data: Data) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let side = min(image.size.width, image.size.height), target = min(side * image.scale, 1000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).jpegData(withCompressionQuality: 0.85) { _ in
            let scale = target / side, size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: (target - size.width) / 2, y: (target - size.height) / 2, width: size.width, height: size.height))
        }
    }
}

/// A song's cover, filling whatever space it is given.
struct Cover: View {
    @Environment(Music.self) private var music
    let song: Song
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } else { PlainSleeve(name: song.song?.album ?? song.title) }
            }
            .clipped()
            .task(id: [song.id, "\(song.thumbnail?.timeIntervalSince1970 ?? 0)"]) {
                let found = await music.covers.image(for: song)
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = found } }
            }
            .accessibilityHidden(true)
    }
}

/// For a song without a cover: a sleeve in one plain colour, with the record showing at its edge.
struct PlainSleeve: View {
    let name: String
    private var colour: Color { Theme.sleeves[name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff } % Theme.sleeves.count] }
    var body: some View {
        Canvas { context, size in
            let side = max(size.width, size.height), centre = CGPoint(x: size.width, y: size.height)
            func disc(_ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)) }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(colour))
            context.fill(disc(side * 0.72), with: .color(.black.opacity(0.55)))
            for step in 0..<9 { context.stroke(disc(side * (0.32 + 0.045 * Double(step))), with: .color(.white.opacity(0.09)), lineWidth: max(side / 260, 0.5)) }
            context.fill(disc(side * 0.24), with: .color(colour))
            context.fill(disc(side * 0.03), with: .color(Theme.canvas))
        }
    }
}
