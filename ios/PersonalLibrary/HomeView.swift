import SwiftUI

struct HomeView: View {
    @Environment(Library.self) private var library

    /// What was left unfinished comes first, then the newest films.
    private var featured: [LibraryFile] {
        let playable = library.inProgress.filter(\.isVideo).prefix(1) + library.movies.filter { library.positions[$0.id] == nil }
        let pictured = playable.filter { !$0.needsMPV || $0.thumbnail != nil }
        return Array((pictured.isEmpty ? Array(playable) : Array(pictured)).prefix(8))
    }

    var body: some View {
        GeometryReader { screen in
            let full = screen.size.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if !featured.isEmpty { Hero(files: featured, height: full * 0.73).padding(.bottom, -10) }
                    if !library.inProgress.isEmpty {
                        Shelf(title: "Continue Watching", height: Theme.card.height, more: .watching) {
                            ForEach(library.inProgress) { MovieCard(file: $0, resumes: true).frame(width: Theme.card.width) }
                        }
                    }
                    if !library.movies.isEmpty {
                        Shelf(title: "Recently Added", height: Theme.card.height, more: .recent) {
                            ForEach(library.movies.prefix(12)) { MovieCard(file: $0).frame(width: Theme.card.width) }
                        }
                    }
                    if !library.photos.isEmpty {
                        Shelf(title: "Photos", height: 150, more: .photos) {
                            ForEach(library.photos.prefix(16)) { PhotoTile(file: $0).frame(width: 150) }
                        }
                    }
                }
                .padding(.top, featured.isEmpty ? screen.safeAreaInsets.top + 16 : 0)
                .padding(.bottom, 32)
            }
            .ignoresSafeArea(edges: .top)
            .scrollEdgeEffectHidden(true, for: .top)
            .refreshable { await library.refresh() }
        }
        .overlay {
            if library.movies.isEmpty && library.photos.isEmpty {
                EmptyShelf(title: library.files.isEmpty ? "Your Library Is Empty" : "No Movies or Photos",
                           detail: !library.manages ? "Movies will appear here when they are added." : library.files.isEmpty ? "Films and photos you upload will appear here." : "Your other uploads are in Library, under Files.")
            }
        }
        .background(Theme.canvas)
        .navigationTitle("Home")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            if library.manages {
                ToolbarItem(placement: .topBarTrailing) { UploadMenu() }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) { AccountMenu() }
        }
    }
}

struct EmptyShelf: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 22, weight: .bold))
            Text(detail).font(.system(size: 17)).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center).padding(32)
    }
}

/// A film's picture, dissolving into its own colours at the foot so words can stand on it.
struct Poster: View {
    let file: LibraryFile
    let height: CGFloat
    var body: some View {
        ArtworkImage(file: file)
            .overlay {
                ArtworkImage(file: file).blur(radius: 36, opaque: true)
                    .overlay(Color.black.opacity(0.45))
                    .mask { LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black, location: 0.82)], startPoint: .top, endPoint: .bottom) }
            }
            .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom).frame(height: 150) }
            .frame(height: height)
            // Pulling the page down stretches the picture instead of showing a gap above it.
            .visualEffect { content, space in
                let pull = max(space.frame(in: .scrollView(axis: .vertical)).minY, 0)
                return content.scaleEffect((height + pull) / height, anchor: .bottom)
            }
    }
}

/// One film at a time across the top of the page, turned by swiping.
private struct Hero: View {
    let files: [LibraryFile]
    let height: CGFloat
    @State private var shown: LibraryFile.ID?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(files) { file in
                    NavigationLink(value: file) { Poster(file: file, height: height) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(file.title)
                        .overlay(alignment: .bottom) { FilmHeading(file: file).padding(.bottom, files.count > 1 ? 56 : 32) }
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shown)
        .scrollIndicators(.never)
        .scrollClipDisabled()
        .frame(height: height)
        .overlay(alignment: .bottom) {
            if files.count > 1 {
                HStack(spacing: 10) {
                    ForEach(files) { file in
                        let on = file.id == (shown ?? files[0].id)
                        Capsule().fill(.white.opacity(on ? 1 : 0.45)).frame(width: on ? 28 : 9, height: 9)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: shown)
                .padding(.bottom, 23)
                .accessibilityHidden(true)
            }
        }
    }
}

/// The title, what it is, and the white button, centred as on Apple TV.
struct FilmHeading: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    @State private var duration: Double?

    var body: some View {
        let position = library.positions[file.id]
        let note = position != nil ? "Continue Watching" : file.modified > .now.addingTimeInterval(-14 * 86_400) ? "Recently Added" : nil
        VStack(spacing: 10) {
            Text(file.title)
                .font(.system(size: 46, weight: .bold)).tracking(-0.8)
                .lineLimit(2).minimumScaleFactor(0.55).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(["Movie", (duration ?? position?.duration).map(WatchPosition.text), file.format].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 17, weight: .semibold))
            if let note { Text(note).font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.6)) }
            HStack(spacing: 12) {
                Button { library.open = file } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                        if let position {
                            Capsule().fill(Theme.ink.opacity(0.25)).frame(width: 40, height: 4)
                                .overlay(alignment: .leading) { Capsule().fill(Theme.ink).frame(width: max(40 * position.fraction, 4), height: 4) }
                            Text(position.timeLeft)
                        } else { Text("Play") }
                    }
                    .frame(minWidth: 163)
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityLabel(position == nil ? "Play \(file.title)" : "Resume \(file.title)")
                MoreMenu(file: file, size: 48).glassEffect(.regular.interactive(), in: .circle)
            }
            .padding(.top, 8)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
        .task(id: file) { duration = await library.artwork.artwork(for: file)?.duration }
    }
}
