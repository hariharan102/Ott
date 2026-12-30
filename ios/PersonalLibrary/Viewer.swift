import AVFoundation
import SwiftUI

/// Covers the screen with one film, sound or photo.
struct Viewer: View {
    @Environment(Library.self) private var library
    @Environment(Desk.self) private var desk
    let file: LibraryFile
    @State private var player: PlayerModel?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if file.isImage { PhotoPages(first: file) }
            else if failed || player?.failed == true {
                VStack(spacing: 10) {
                    Text("This \(file.format) file can't be played").font(.system(size: 22, weight: .bold))
                    if library.manages {
                        Text("Save a copy and open it in a player such as VLC.").foregroundStyle(.secondary)
                        Button("Save a Copy") { library.open = nil; desk.saveCopy(file, from: library) }.buttonStyle(PrimaryButtonStyle()).padding(.top, 14)
                    }
                }
                .multilineTextAlignment(.center).padding(24)
            } else if let player { PlayerView(file: file, model: player) }
            else { ProgressView() }
        }
        .overlay(alignment: .topLeading) {
            if player == nil || player?.failed == true || failed {
                Button("Close", systemImage: "xmark") { library.open = nil }
                    .labelStyle(.iconOnly).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).contentShape(.circle)
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).padding(16)
            }
        }
        .task { if !file.isImage { await start() } }
        .task {
            // Turning while the cover still slides in would lay it out for the wrong side.
            guard file.isVideo, (try? await Task.sleep(for: .seconds(0.7))) != nil else { return }
            Turning.turn(.landscapeRight, allowing: .allButUpsideDown)
        }
        .onDisappear { if file.isVideo { Turning.turn(.portrait, allowing: .portrait) } }
        .onDisappear { if !file.isImage { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) } }
    }

    private func start() async {
        // Sound even with the ring switch off, as any film app does.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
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

/// The library's photos, turned by swiping and enlarged by pinching.
private struct PhotoPages: View {
    @Environment(Library.self) private var library
    let first: LibraryFile
    @State private var shown: LibraryFile.ID?

    var body: some View {
        TabView(selection: Binding(get: { shown ?? first.id }, set: { shown = $0 })) {
            ForEach(library.photos) { PhotoPage(file: $0).tag($0.id) }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea()
    }
}

private struct PhotoPage: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    @State private var photo: CGImage?
    @State private var failed = false
    var body: some View {
        ZStack {
            if let photo { ZoomingImage(image: photo).accessibilityLabel(file.title) }
            else if failed { Text("This photo can't be shown").foregroundStyle(.secondary) }
            else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            if let data = try? await library.api.data(file), let image = ArtworkStore.decode(data, limit: 3000) { photo = image }
            else if !Task.isCancelled { failed = true }
        }
    }
}

private struct ZoomingImage: UIViewRepresentable {
    let image: CGImage
    func makeUIView(context: Context) -> Zoomer { Zoomer(image: UIImage(cgImage: image)) }
    func updateUIView(_ view: Zoomer, context: Context) {}

    final class Zoomer: UIScrollView, UIScrollViewDelegate {
        private let picture: UIImageView
        init(image: UIImage) {
            picture = UIImageView(image: image)
            super.init(frame: .zero)
            picture.contentMode = .scaleAspectFit
            delegate = self
            maximumZoomScale = 5
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            addSubview(picture)
            let twice = UITapGestureRecognizer(target: self, action: #selector(twice))
            twice.numberOfTapsRequired = 2
            addGestureRecognizer(twice)
        }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() { super.layoutSubviews(); if zoomScale == 1 { picture.frame = bounds; contentSize = bounds.size } }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
        @objc private func twice() { setZoomScale(zoomScale > 1 ? 1 : 2.5, animated: true) }
    }
}
