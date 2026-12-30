import SwiftUI

/// A heading, with an arrow when there is more behind it, and a row that runs off the edge of the screen.
struct Shelf<Content: View>: View {
    let title: String
    var more: Place?
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ShelfTitle(title: title, more: more)
            ScrollView(.horizontal) { LazyHStack(alignment: .top, spacing: spacing) { content }.scrollTargetLayout() }
                .contentMargins(.horizontal, Theme.gutter, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned).scrollIndicators(.never)
        }
    }
}

struct ShelfTitle: View {
    @Environment(Desk.self) private var desk
    let title: String
    var more: Place?
    var body: some View {
        Group {
            if let more {
                Button { desk.open(more) } label: {
                    HStack(spacing: 5) { Text(title); Image(systemName: "chevron.right").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.quiet) }.contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else { Text(title) }
        }
        .font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader).padding(.horizontal, Theme.gutter)
    }
}

/// A square cover with its two lines beneath.
struct AlbumTile: View {
    @Environment(Desk.self) private var desk
    let album: Album
    var width: CGFloat?
    var body: some View {
        Button { desk.open(.album(album.id)) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Cover(song: album.cover).aspectRatio(1, contentMode: .fit).sleeve().padding(.bottom, 6)
                Text(album.title).font(.system(size: 14))
                Text(album.artist).font(.system(size: 14)).foregroundStyle(Theme.quiet)
            }
            .lineLimit(1).frame(width: width)
        }
        .buttonStyle(PressStyle()).contextMenu { AlbumActions(album: album) }
        .accessibilityLabel("\(album.title), \(album.artist)")
    }
}

struct ArtistTile: View {
    @Environment(Desk.self) private var desk
    let artist: Artist
    var body: some View {
        Button { desk.open(.artist(artist.id)) } label: {
            VStack(spacing: 8) {
                if let song = artist.albums.first?.cover { Cover(song: song).frame(width: 132, height: 132).clipShape(.circle).overlay { Circle().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5) } }
                Text(artist.name).font(.system(size: 14)).lineLimit(1)
            }
            .frame(width: 132)
        }
        .buttonStyle(PressStyle())
    }
}

/// The tall card: the cover, and its own colours running on beneath the words.
private struct PickCard: View {
    @Environment(Desk.self) private var desk
    let kind: String
    let album: Album
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind).font(.system(size: 14)).foregroundStyle(Theme.quiet)
            Button { desk.open(.album(album.id)) } label: {
                VStack(spacing: 0) {
                    Cover(song: album.cover).frame(width: 256, height: 256)
                    VStack(spacing: 2) {
                        Text(album.title).font(.system(size: 16, weight: .semibold))
                        Text(album.artist).font(.system(size: 14)).opacity(0.8)
                    }
                    .lineLimit(1).foregroundStyle(.white).padding(.horizontal, 16).frame(width: 256, height: 84)
                    .background { Cover(song: album.cover).frame(width: 256, height: 256).scaleEffect(y: -1).blur(radius: 40, opaque: true).overlay(.black.opacity(0.32)).frame(height: 84, alignment: .top).clipped() }
                }
                .sleeve(14)
            }
            .buttonStyle(PressStyle()).contextMenu { AlbumActions(album: album) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct HomeView: View {
    @Environment(Music.self) private var music
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                UploadRow()
                if !music.songs.isEmpty {
                    Shelf(title: "Top Picks for You", spacing: 14) { ForEach(picks, id: \.album.id) { PickCard(kind: $0.kind, album: $0.album) } }
                    if !music.recent.isEmpty { Shelf(title: "Recently Played") { ForEach(music.recent) { AlbumTile(album: $0, width: 156) } } }
                    if !music.favourites.isEmpty { VStack(alignment: .leading, spacing: 10) { ShelfTitle(title: "Favourite Songs", more: .favourites); SongColumns(songs: Array(music.favourites.prefix(16))) } }
                    Shelf(title: "Recently Added", more: .albums) { ForEach(music.albums.prefix(12)) { AlbumTile(album: $0, width: 156) } }
                    if !music.artists.isEmpty { Shelf(title: "Artists", more: .artists, spacing: 16) { ForEach(music.artists.prefix(12)) { ArtistTile(artist: $0) } } }
                }
            }
            .padding(.vertical, 8)
        }
        .refreshable { await music.refresh() }
        .overlay { if music.songs.isEmpty { NoSongs() } }
        .navigationTitle("Home").toolbarTitleDisplayMode(.inlineLarge)
        .toolbar { PageTools() }
    }

    /// What was kept and what was heard say what someone likes. The newest fill the rest.
    private var picks: [(kind: String, album: Album)] {
        var seen = Set<Album.ID>(), found: [(String, Album)] = []
        func add(_ kind: String, _ albums: [Album]) { for album in albums where found.count < 8 && seen.insert(album.id).inserted { found.append((kind, album)) } }
        let kept = Set(music.kept)
        add("From Your Favourites", music.albums.filter { $0.songs.contains { kept.contains($0.id) } }.prefix(3).map { $0 })
        add("Newly Added", Array(music.albums.prefix(3)))
        add("Listen Again", Array(music.recent.prefix(3)))
        add("From Your Library", music.albums)
        return found
    }
}

struct NoSongs: View {
    @Environment(Music.self) private var music
    @Environment(Desk.self) private var desk
    var body: some View {
        if music.reading == nil, music.sending.isEmpty {
            Blank(title: "No Music Yet", detail: music.manages ? "Add songs from Files on this iPhone." : "Songs will appear here when they are added.") {
                if music.manages { Button("Add Music") { desk.choosing = true }.buttonStyle(PrimaryButtonStyle()).padding(.top, 16) }
            }
        }
    }
}

struct NewView: View {
    @Environment(Music.self) private var music
    @Environment(Desk.self) private var desk
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                UploadRow()
                if !music.songs.isEmpty {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 12) {
                            ForEach(music.albums.prefix(6)) { album in
                                Button { desk.open(.album(album.id)) } label: {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text("New Album").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.quiet)
                                        Text(album.title).font(.system(size: 21))
                                        Text(album.artist).font(.system(size: 21)).foregroundStyle(Theme.quiet)
                                        Cover(song: album.cover).frame(height: 236).sleeve(10).padding(.top, 8)
                                    }
                                    .lineLimit(1).containerRelativeFrame(.horizontal) { width, _ in width }
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, Theme.gutter, for: .scrollContent).scrollTargetBehavior(.viewAligned).scrollIndicators(.never)
                    VStack(alignment: .leading, spacing: 10) { ShelfTitle(title: "Latest Songs", more: .songs); SongColumns(songs: Array(music.songs.prefix(24))) }
                    Shelf(title: "New Albums", more: .albums) { ForEach(music.albums.prefix(12)) { AlbumTile(album: $0, width: 156) } }
                }
            }
            .padding(.vertical, 8)
        }
        .refreshable { await music.refresh() }
        .overlay { if music.songs.isEmpty { NoSongs() } }
        .navigationTitle("New").toolbarTitleDisplayMode(.inlineLarge)
        .toolbar { PageTools() }
    }
}

/// Songs four to a column, turned like pages.
struct SongColumns: View {
    let songs: [Song]
    var body: some View {
        ScrollView(.horizontal) {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(56), spacing: 0), count: min(songs.count, 4)), spacing: 12) {
                ForEach(Array(songs.enumerated()), id: \.element.id) { at, _ in
                    SongRow(songs: songs, at: at, line: at % 4 != min(songs.count, 4) - 1).containerRelativeFrame(.horizontal) { width, _ in width - 12 }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, Theme.gutter, for: .scrollContent).scrollTargetBehavior(.viewAligned).scrollIndicators(.never)
    }
}

struct LibraryView: View {
    @Environment(Music.self) private var music
    @Environment(Desk.self) private var desk
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                UploadRow()
                VStack(spacing: 0) {
                    row("Artists", "music.microphone", .artists)
                    row("Albums", "square.stack", .albums)
                    row("Songs", "music.note", .songs)
                    row("Favourite Songs", "star", .favourites)
                }
                if !music.songs.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ShelfTitle(title: "Recently Added")
                        AlbumGrid(albums: Array(music.albums.prefix(30)))
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .refreshable { await music.refresh() }
        .navigationTitle("Library").toolbarTitleDisplayMode(.inlineLarge)
        .toolbar { PageTools() }
    }

    private func row(_ name: String, _ icon: String, _ place: Place) -> some View {
        Button { desk.open(place) } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Theme.accent).frame(width: 28)
                Text(name).font(.system(size: 20))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .frame(height: 50).contentShape(.rect)
            .overlay(alignment: .bottom) { Theme.hairline.frame(height: 0.5).padding(.leading, 42) }
        }
        .buttonStyle(PressStyle()).padding(.horizontal, Theme.gutter)
    }
}

struct AlbumGrid: View {
    let albums: [Album]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)], spacing: 18) { ForEach(albums) { AlbumTile(album: $0) } }.padding(.horizontal, Theme.gutter)
    }
}
