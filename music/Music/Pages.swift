import SwiftUI

struct PlaceView: View {
    @Environment(Music.self) private var music
    let place: Place
    var body: some View {
        switch place {
        case .album(let id): if let album = music.albums.first(where: { $0.id == id }) { AlbumView(album: album) } else { gone }
        case .artist(let id): if let artist = music.artists.first(where: { $0.id == id }) { ArtistView(artist: artist) } else { gone }
        case .songs: SongList(title: "Songs", songs: music.songs.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
        case .favourites: SongList(title: "Favourite Songs", songs: music.favourites)
        case .albums:
            ScrollView { AlbumGrid(albums: music.albums).padding(.vertical, 8) }
                .overlay { if music.albums.isEmpty { Blank(title: "No Albums", detail: "Songs you add will be gathered into albums here.") } }
                .navigationTitle("Albums").toolbarTitleDisplayMode(.inlineLarge)
        case .artists: ArtistList()
        }
    }
    private var gone: some View { Blank(title: "Not Here Any More", detail: "It was removed from the library.").frame(maxWidth: .infinity, maxHeight: .infinity) }
}

/// Play and Shuffle, side by side above every list.
struct PlayButtons: View {
    @Environment(Player.self) private var player
    let songs: [Song]
    var body: some View {
        HStack(spacing: 14) {
            Button { player.straight(songs) } label: { Label("Play", systemImage: "play.fill") }
            Button { player.shuffle(songs) } label: { Label("Shuffle", systemImage: "shuffle") }
        }
        .buttonStyle(WideButtonStyle()).disabled(songs.isEmpty)
    }
}

struct SongActions: View {
    @Environment(Music.self) private var music
    @Environment(Player.self) private var player
    @Environment(Desk.self) private var desk
    let song: Song
    var body: some View {
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { player.add(song, next: true) }
        Button("Play Last", systemImage: "text.line.last.and.arrowtriangle.forward") { player.add(song, next: false) }
        Button(music.isKept(song) ? "Undo Favourite" : "Favourite", systemImage: music.isKept(song) ? "star.slash" : "star") { music.toggleKept(song) }
        Divider()
        if let album = music.albums.first(where: { $0.songs.contains { $0.id == song.id } }) { Button("Go to Album", systemImage: "square.stack") { desk.open(.album(album.id)) } }
        if let artist = music.artists.first(where: { $0.id == song.artist.lowercased() }) { Button("Go to Artist", systemImage: "music.microphone") { desk.open(.artist(artist.id)) } }
        if music.manages {
            Divider()
            Button("Edit", systemImage: "pencil") { desk.playing = false; desk.editing = song }
            Button("Delete", systemImage: "trash", role: .destructive) { desk.playing = false; music.deleting = song }
        }
    }
}

struct AlbumActions: View {
    @Environment(Player.self) private var player
    let album: Album
    var body: some View {
        Button("Play", systemImage: "play") { player.straight(album.songs) }
        Button("Shuffle", systemImage: "shuffle") { player.shuffle(album.songs) }
    }
}

struct MoreButton: View {
    let song: Song
    var body: some View {
        Menu { SongActions(song: song) } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(width: 40, height: 44).contentShape(.rect) }
            .foregroundStyle(Theme.ink).accessibilityLabel("More about \(song.title)")
    }
}

/// Bars that move while the song is on.
struct OnMark: View {
    @Environment(Player.self) private var player
    var body: some View { Image(systemName: "waveform").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent).symbolEffect(.variableColor.iterative, isActive: player.playing) }
}

struct SongRow: View {
    @Environment(Player.self) private var player
    let songs: [Song]
    let at: Int
    var line = true
    var body: some View {
        let song = songs[at], on = player.current?.id == song.id
        HStack(spacing: 0) {
            Button { player.play(songs, at: at) } label: {
                HStack(spacing: 12) {
                    Cover(song: song).frame(width: 46, height: 46).overlay { if on { Color.black.opacity(0.45); Image(systemName: "waveform").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).symbolEffect(.variableColor.iterative, isActive: player.playing) } }.sleeve(6)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(song.title).font(.system(size: 16))
                        Text(song.artist).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle()).accessibilityLabel("Play \(song.title), \(song.artist)")
            MoreButton(song: song)
        }
        .frame(height: 56)
        .overlay(alignment: .bottom) { if line { Theme.hairline.frame(height: 0.5).padding(.leading, 58) } }
        .contextMenu { SongActions(song: song) }
    }
}

struct SongRows: View {
    let songs: [Song]
    var body: some View { LazyVStack(spacing: 0) { ForEach(Array(songs.enumerated()), id: \.element.id) { at, _ in SongRow(songs: songs, at: at) } }.padding(.leading, Theme.gutter).padding(.trailing, 8) }
}

struct SongList: View {
    @Environment(Music.self) private var music
    let title: String
    let songs: [Song]
    var body: some View {
        ScrollView {
            if !songs.isEmpty { VStack(spacing: 16) { PlayButtons(songs: songs).padding(.horizontal, Theme.gutter); SongRows(songs: songs) }.padding(.vertical, 8) }
        }
        .refreshable { await music.refresh() }
        .overlay { if songs.isEmpty { Blank(title: "No \(title)", detail: title == "Songs" ? "Songs that are added will be listed here." : "Choose Favourite in a song's menu to find it here.") } }
        .navigationTitle(title).toolbarTitleDisplayMode(.inlineLarge)
    }
}

struct ArtistList: View {
    @Environment(Music.self) private var music
    @Environment(Desk.self) private var desk
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(music.artists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { artist in
                    Button { desk.open(.artist(artist.id)) } label: {
                        HStack(spacing: 14) {
                            if let song = artist.albums.first?.cover { Cover(song: song).frame(width: 48, height: 48).clipShape(.circle) }
                            Text(artist.name).font(.system(size: 17)).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.tertiary)
                        }
                        .frame(height: 64).contentShape(.rect)
                        .overlay(alignment: .bottom) { Theme.hairline.frame(height: 0.5).padding(.leading, 62) }
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, Theme.gutter)
        }
        .overlay { if music.artists.isEmpty { Blank(title: "No Artists", detail: "Artists of the songs you add will be listed here.") } }
        .navigationTitle("Artists").toolbarTitleDisplayMode(.inlineLarge)
    }
}

struct AlbumView: View {
    @Environment(Music.self) private var music
    @Environment(Player.self) private var player
    @Environment(Desk.self) private var desk
    let album: Album

    var body: some View {
        let artist = music.artists.first { $0.id == album.artist.lowercased() }
        ScrollView {
            VStack(spacing: 20) {
                Cover(song: album.cover).frame(width: 264, height: 264).sleeve(10).shadow(color: .black.opacity(0.25), radius: 20, y: 10).padding(.top, 8)
                VStack(spacing: 2) {
                    Text(album.title).font(.system(size: 22, weight: .bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    Button(album.artist) { if let artist { desk.open(.artist(artist.id)) } }.buttonStyle(PressStyle()).font(.system(size: 20)).foregroundStyle(Theme.accent).disabled(artist == nil)
                    if let year = album.year { Text(String(year)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet).padding(.top, 2) }
                }
                .padding(.horizontal, Theme.gutter)
                PlayButtons(songs: album.songs).padding(.horizontal, Theme.gutter)
                LazyVStack(spacing: 0) {
                    Theme.hairline.frame(height: 0.5)
                    ForEach(Array(album.songs.enumerated()), id: \.element.id) { at, song in track(at, song) }
                }
                .padding(.leading, Theme.gutter)
                Text(footer).font(.system(size: 14)).foregroundStyle(Theme.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.gutter)
                let others = artist?.albums.filter { $0.id != album.id } ?? []
                if !others.isEmpty { Shelf(title: "More by \(album.artist)") { ForEach(others) { AlbumTile(album: $0, width: 156) } }.padding(.top, 12) }
            }
            .padding(.bottom, 24)
        }
        .refreshable { await music.refresh() }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func track(_ at: Int, _ song: Song) -> some View {
        HStack(spacing: 0) {
            Button { player.play(album.songs, at: at) } label: {
                HStack(spacing: 14) {
                    Group { if player.current?.id == song.id { OnMark() } else { Text(song.song?.track ?? at + 1, format: .number.grouping(.never)).foregroundStyle(Theme.quiet).monospacedDigit() } }.frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(song.title)
                        if song.artist != album.artist { Text(song.artist).font(.system(size: 13)).foregroundStyle(Theme.quiet) }
                    }
                    .lineLimit(1)
                    if music.isKept(song) { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Theme.quiet).accessibilityLabel("Favourite") }
                    Spacer(minLength: 4)
                }
                .font(.system(size: 16)).contentShape(.rect)
            }
            .buttonStyle(PressStyle()).accessibilityLabel("Play \(song.title)")
            MoreButton(song: song).padding(.trailing, 8)
        }
        .frame(height: 52)
        .overlay(alignment: .bottom) { Theme.hairline.frame(height: 0.5).padding(.leading, 38) }
        .contextMenu { SongActions(song: song) }
    }

    private var footer: String {
        let known = album.songs.compactMap(\.seconds)
        guard known.count == album.songs.count else { return album.count }
        let minutes = max(Int((known.reduce(0, +) / 60).rounded()), 1)
        return "\(album.count), \(minutes == 1 ? "1 minute" : "\(minutes) minutes")"
    }
}

struct ArtistView: View {
    @Environment(Music.self) private var music
    @Environment(Player.self) private var player
    let artist: Artist
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Cover(song: artist.albums.first?.cover ?? artist.songs[0]).frame(height: 420)
                    .overlay { LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom) }
                    .overlay(alignment: .bottom) {
                        HStack(alignment: .center) {
                            Text(artist.name).font(.system(size: 34, weight: .bold)).foregroundStyle(.white).lineLimit(2).accessibilityAddTraits(.isHeader)
                            Spacer()
                            Button("Play \(artist.name)", systemImage: "play.fill") { player.straight(artist.songs) }
                                .labelStyle(.iconOnly).font(.system(size: 18)).foregroundStyle(.white).frame(width: 48, height: 48).background(Theme.accent, in: .circle).buttonStyle(PressStyle())
                        }
                        .padding(Theme.gutter)
                    }
                    .visualEffect { content, space in
                        let pull = max(space.frame(in: .scrollView(axis: .vertical)).minY, 0)
                        return content.scaleEffect((420 + pull) / 420, anchor: .bottom)
                    }
                VStack(alignment: .leading, spacing: 6) { ShelfTitle(title: "Songs"); SongColumns(songs: artist.songs) }
                Shelf(title: "Albums") { ForEach(artist.albums) { AlbumTile(album: $0, width: 156) } }
            }
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top).scrollEdgeEffectHidden(true, for: .top)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SearchView: View {
    @Environment(Music.self) private var music
    @Environment(Desk.self) private var desk
    @State private var query = ""

    var body: some View {
        let blank = query.trimmingCharacters(in: .whitespaces).isEmpty, found = blank ? [] : music.search(query)
        ScrollView {
            if blank {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) { ForEach(music.artists) { artist in tile(artist) } }
                    .padding(.horizontal, Theme.gutter).padding(.vertical, 8)
            } else if !found.isEmpty {
                let words = query.trimmingCharacters(in: .whitespaces)
                let albums = music.albums.filter { $0.title.localizedStandardContains(words) || $0.artist.localizedStandardContains(words) }
                VStack(alignment: .leading, spacing: 24) {
                    if !albums.isEmpty { Shelf(title: "Albums") { ForEach(albums) { AlbumTile(album: $0, width: 156) } } }
                    VStack(alignment: .leading, spacing: 6) { ShelfTitle(title: "Songs"); SongRows(songs: found) }
                }
                .padding(.vertical, 8)
            }
        }
        .overlay { if !blank, found.isEmpty { ContentUnavailableView.search(text: query) } }
        .navigationTitle("Search").toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: $query, prompt: "Artists, Songs and Albums").autocorrectionDisabled()
    }

    /// A coloured tile with the record standing askew in its corner.
    private func tile(_ artist: Artist) -> some View {
        let colour = Theme.sleeves[artist.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff } % Theme.sleeves.count]
        return Button { desk.open(.artist(artist.id)) } label: {
            colour.frame(height: 104)
                .overlay(alignment: .bottomTrailing) {
                    if let song = artist.albums.first?.cover { Cover(song: song).frame(width: 76, height: 76).sleeve(6).rotationEffect(.degrees(20)).shadow(color: .black.opacity(0.3), radius: 6, y: 2).offset(x: 14, y: 10) }
                }
                .overlay(alignment: .topLeading) { Text(artist.name).font(.system(size: 16, weight: .bold)).foregroundStyle(.white).multilineTextAlignment(.leading).lineLimit(2).padding(12).padding(.trailing, 40) }
                .clipShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(PressStyle()).accessibilityLabel(artist.name)
    }
}
