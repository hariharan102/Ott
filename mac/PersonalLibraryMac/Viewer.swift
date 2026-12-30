import SwiftUI

/// Covers the window with one film, sound or photo.
struct Viewer: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    @State private var player: PlayerModel?
    @State private var photo: CGImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if failed || player?.failed == true {
                unavailable
            } else if let player {
                PlayerView(file: file, model: player)
            } else if let photo {
                Image(decorative: photo, scale: 1).resizable().scaledToFit()
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            if !controlled { HStack(spacing: 12) {
                Button("Back", systemImage: "chevron.left") { library.open = nil }
                    .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.extraLarge)
                    .keyboardShortcut(.cancelAction)
                    .help("Back to the library")
                Text(file.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
            }
            .padding(.leading, 20).padding(.top, 20) }
        }
        .overlay {
            if file.isImage {
                HStack {
                    step(-1, "Previous photo", "chevron.left", .leftArrow)
                    Spacer()
                    step(1, "Next photo", "chevron.right", .rightArrow)
                }
                .padding(20)
            }
        }
        .task { await start() }
    }

    /// The player brings its own way back.
    private var controlled: Bool { player != nil && player?.failed != true && !failed }

    private var unavailable: some View {
        VStack(spacing: 8) {
            Text(file.isImage ? "This photo can't be shown" : "This \(file.format) file can't be played").font(.system(size: 24, weight: .medium))
            Text(file.isImage ? "Save a copy and open it in another app" : "Save a copy and open it in a player such as VLC or IINA").foregroundStyle(.secondary)
            Button("Save a copy") { library.saveCopy(file) }.buttonStyle(PrimaryButtonStyle()).padding(.top, 16)
        }
    }

    @ViewBuilder private func step(_ by: Int, _ label: String, _ icon: String, _ key: KeyEquivalent) -> some View {
        let photos = library.photos
        if let index = photos.firstIndex(of: file), photos.indices.contains(index + by) {
            Button(label, systemImage: icon) { library.open = photos[index + by] }
                .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.extraLarge)
                .keyboardShortcut(key, modifiers: [])
                .help(label)
        }
    }

    private func start() async {
        if file.isImage {
            if let data = try? await library.api.data(file), let image = ArtworkStore.decode(data, limit: 4096) { photo = image }
            else if !Task.isCancelled { failed = true }
            return
        }
        // Apple's player first, for its battery life and picture in picture. mpv takes what that cannot open.
        for apple in file.needsMPV ? [false] : [true, false] {
            guard let source = try? await library.api.source(file) else { break }
            let engine: any PlayerEngine = apple ? AppleEngine(asset: source.asset) : MPVEngine(url: source.url, cookies: source.cookies)
            let next = PlayerModel(engine: engine, id: file.id)
            await next.load(from: library.positions[file.id]?.seconds)
            if Task.isCancelled { next.stop(); return }
            if next.failed { next.stop(); continue }
            player = next
            next.play()
            return
        }
        failed = true
    }
}
