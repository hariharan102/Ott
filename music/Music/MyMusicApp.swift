import SwiftUI

@main
struct MyMusicApp: App {
    @State private var music: Music
    @State private var player: Player

    init() {
        let music = Music()
        _music = State(initialValue: music)
        _player = State(initialValue: Player(api: music.api, covers: music.covers))
    }

    var body: some Scene {
        WindowGroup { RootView().environment(music).environment(player).tint(Theme.accent) }
    }
}

struct RootView: View {
    @Environment(Music.self) private var music
    @Environment(Player.self) private var player
    @Environment(\.scenePhase) private var scene

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            switch music.phase {
            case .opening: ProgressView()
            case .offline:
                Blank(title: music.trouble == nil ? "You're Offline" : "The Library Isn't Answering", detail: music.trouble ?? "Check your internet connection, then try again.") {
                    Button("Try Again") { Task { await music.connect() } }.buttonStyle(PrimaryButtonStyle()).padding(.top, 16)
                }
            case .waiting:
                Blank(title: "Almost There", detail: "\(music.trouble ?? "")\n\(music.email)") {
                    Button("Check Again") { Task { await music.connect() } }.buttonStyle(PrimaryButtonStyle()).padding(.top, 16)
                    Button("Sign Out") { Task { await music.signOut() } }.frame(minHeight: 44)
                }
            case .signedOut: DoorView()
            case .ready: Shell()
            }
        }
        .alert("My Music", isPresented: Binding(get: { music.message != nil || player.problem != nil }, set: { if !$0 { music.message = nil; player.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(music.message ?? player.problem ?? "") }
        .onChange(of: music.phase) { _, phase in if phase == .signedOut || phase == .waiting { player.stop() } }
        .onChange(of: music.songs) { _, songs in player.follow(songs) }
        .onChange(of: scene) { _, now in
            guard now == .active else { return }
            Task { if music.phase == .offline || music.phase == .waiting { await music.connect() } else { await music.refresh() } }
        }
        .onChange(of: music.sending.isEmpty && music.reading == nil) { _, none in UIApplication.shared.isIdleTimerDisabled = !none }
        #if DEBUG && targetEnvironment(macCatalyst)
        // A window the size of an iPhone, for looking at the app without a simulator.
        .onAppear {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.sizeRestrictions?.minimumSize = CGSize(width: 402, height: 874)
                scene.sizeRestrictions?.maximumSize = CGSize(width: 402, height: 874)
            }
        }
        #endif
        .task {
            Intake.clearLeftovers()
            await music.connect()
            #if DEBUG
            // Lets a script open any screen for a screenshot, against the test cloud only.
            let env = ProcessInfo.processInfo.environment
            if music.phase == .signedOut, let email = env["MUSIC_TEST_EMAIL"] { await music.signIn(email: email, password: env["MUSIC_TEST_PASSWORD"] ?? "") }
            if let at = env["MUSIC_TEST_PLAY"].flatMap(Int.init), let album = music.albums.first { player.play(env["MUSIC_TEST_ALL"] == nil ? album.songs : music.songs, at: at) }
            if let paths = env["MUSIC_TEST_STAGE"] { await music.stage(paths.split(separator: "|").map { URL(filePath: String($0)) }) }
            if env["MUSIC_TEST_SEND"] != nil { music.sendStaged() }
            #endif
        }
    }
}
