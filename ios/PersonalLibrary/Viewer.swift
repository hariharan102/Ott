import AVFoundation
import SwiftUI

/// Covers the screen with one film.
struct Viewer: View {
    @Environment(Library.self) private var library
    @Environment(Desk.self) private var desk
    let file: LibraryFile
    @State private var player: PlayerModel?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if failed || player?.failed == true {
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
        .task { await start() }
        .task {
            // Turning while the cover still slides in would lay it out for the wrong side.
            guard (try? await Task.sleep(for: .seconds(0.7))) != nil else { return }
            Turning.turn(.landscapeRight, allowing: .allButUpsideDown)
        }
        .onDisappear {
            Turning.turn(.portrait, allowing: .portrait)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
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
