import SwiftUI

enum Page: String { case home, new, library, search }

/// Where a tap can lead from any page.
enum Place: Hashable { case album(Album.ID), artist(Artist.ID), songs, albums, artists, favourites }

/// What the pages share: which one is open, and the sheets that lie over them.
@MainActor @Observable
final class Desk {
    var page = Page.home
    var paths: [Page: [Place]] = [:]
    var choosing = false
    var editing: Song?
    /// The player, over everything.
    var playing = false
    func open(_ place: Place) {
        playing = false
        paths[page, default: []].append(place)
    }
}

struct Shell: View {
    @Environment(Music.self) private var music
    @Environment(Player.self) private var player
    @State private var desk = Desk()
    @Namespace private var bar

    var body: some View {
        @Bindable var desk = desk
        @Bindable var music = music
        TabView(selection: $desk.page) {
            Tab("Home", systemImage: "house.fill", value: Page.home) { stack(.home) { HomeView() } }
            Tab("New", systemImage: "square.grid.2x2.fill", value: Page.new) { stack(.new) { NewView() } }
            Tab("Library", systemImage: "music.note.square.stack.fill", value: Page.library) { stack(.library) { LibraryView() } }
            Tab("Search", systemImage: "magnifyingglass", value: Page.search, role: .search) { stack(.search) { SearchView() } }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: player.current != nil) {
            NowBar().matchedTransitionSource(id: "player", in: bar)
        }
        .fullScreenCover(isPresented: $desk.playing) {
            NowPlaying().environment(music).environment(player).environment(desk).navigationTransition(.zoom(sourceID: "player", in: bar))
        }
        .environment(desk)
        .onChange(of: player.current?.id, initial: true) { _, now in
            if let now { music.heard(now) } else { desk.playing = false }
        }
        .sheet(isPresented: $desk.choosing) {
            FilePicker { urls in
                desk.choosing = false
                // The next sheet waits until this one has gone.
                Task { try? await Task.sleep(for: .seconds(0.6)); await music.stage(urls) }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: Binding(get: { !music.staged.isEmpty }, set: { if !$0 { music.discardStaged() } })) { AddSheet().environment(music) }
        .sheet(item: $desk.editing) { EditSheet(song: $0).environment(music) }
        .alert("Delete “\(music.deleting?.title ?? "")”?", isPresented: Binding(get: { music.deleting != nil }, set: { if !$0 { music.deleting = nil } })) {
            Button("Delete", role: .destructive) { [song = music.deleting] in if let song { Task { await music.delete(song) } } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This removes the song from your storage for everyone. It can't be undone.") }
        #if DEBUG
        .task {
            let env = ProcessInfo.processInfo.environment
            if let page = env["MUSIC_TEST_PAGE"].flatMap(Page.init) { desk.page = page }
            if env["MUSIC_TEST_ALBUM"] != nil, let album = music.albums.first { desk.open(.album(album.id)) }
            if env["MUSIC_TEST_ARTIST"] != nil, let artist = music.artists.first { desk.open(.artist(artist.id)) }
            if env["MUSIC_TEST_SONGS"] != nil { desk.open(.songs) }
            if env["MUSIC_TEST_EDIT"] != nil { desk.editing = music.songs.first }
            if env["MUSIC_TEST_PLAYER"] != nil { try? await Task.sleep(for: .seconds(1)); desk.playing = true }
        }
        #endif
    }

    private func stack(_ page: Page, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack(path: Binding(get: { desk.paths[page] ?? [] }, set: { desk.paths[page] = $0 })) {
            content().navigationDestination(for: Place.self) { PlaceView(place: $0) }
        }
    }
}

/// The buttons at the top right of the main pages.
struct PageTools: ToolbarContent {
    @Environment(Music.self) private var music
    @Environment(Desk.self) private var desk
    var body: some ToolbarContent {
        if music.manages {
            ToolbarItem(placement: .topBarTrailing) { Button("Add music", systemImage: "plus") { desk.choosing = true } }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Section(music.manages ? "\(music.email) (admin)" : music.email) {
                    Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") { Task { await music.signOut() } }
                }
            } label: { Text(music.email.prefix(1).uppercased()).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink) }
            .accessibilityLabel("Account")
        }
    }
}

/// What is playing, just above the tabs.
private struct NowBar: View {
    @Environment(Player.self) private var player
    @Environment(Desk.self) private var desk
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    var body: some View {
        if let song = player.current {
            HStack(spacing: 4) {
                Button { desk.playing = true } label: {
                    HStack(spacing: 10) {
                        Cover(song: song).frame(width: 32, height: 32).sleeve(6)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(song.title).font(.system(size: 14, weight: .semibold))
                            Text(song.artist).font(.system(size: 12)).foregroundStyle(Theme.quiet)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel("Playing \(song.title), \(song.artist)")
                Button(player.playing ? "Pause" : "Play", systemImage: player.playing ? "pause.fill" : "play.fill") { player.toggle() }
                    .labelStyle(.iconOnly).font(.system(size: 19)).frame(width: 40, height: 44).contentTransition(.symbolEffect(.replace))
                if placement != .inline {
                    Button("Next", systemImage: "forward.fill") { player.next() }.labelStyle(.iconOnly).font(.system(size: 19)).frame(width: 40, height: 44)
                }
            }
            .buttonStyle(.plain).padding(.leading, 14).padding(.trailing, 8)
        }
    }
}

/// Songs on their way in, at the top of the pages until they are there.
struct UploadRow: View {
    @Environment(Music.self) private var music
    var body: some View {
        if let words {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(words).lineLimit(1)
                    Spacer()
                    if let item = music.sending.first { Text(item.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(Theme.quiet) }
                }
                .font(.system(size: 15, weight: .medium))
                if let item = music.sending.first, music.reading == nil { ProgressView(value: item.fraction) } else { ProgressView().progressViewStyle(.linear) }
                Text("Keep the app open until this is done").font(.system(size: 13)).foregroundStyle(Theme.quiet)
            }
            .padding(16).background(Theme.raised, in: .rect(cornerRadius: 16)).padding(.horizontal, Theme.gutter)
        }
    }
    private var words: String? {
        if let reading = music.reading { return reading }
        guard let item = music.sending.first else { return nil }
        return "Adding “\(item.about.title ?? "")”" + (music.sending.count > 1 ? " and \(music.sending.count - 1) more" : "")
    }
}
