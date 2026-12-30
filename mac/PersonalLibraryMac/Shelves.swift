import SwiftUI

/// Loads a file's artwork, and shows its name on plain graphite when there is none.
struct ArtworkImage: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    @State private var artwork: Artwork?
    @State private var missing = false

    var body: some View {
        Color.clear
            .overlay {
                if let artwork {
                    Image(decorative: artwork.image, scale: 1).resizable().scaledToFill().transition(.opacity)
                } else if missing {
                    Theme.raised.overlay { Image(systemName: file.icon).font(.system(size: 28, weight: .light)).foregroundStyle(.tertiary) }
                } else { Theme.raised }
            }
            .clipped()
            .task(id: file) {
                let result = await library.artwork.artwork(for: file)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) { artwork = result; missing = result == nil }
            }
    }
}

struct FileActions: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    var body: some View {
        if file.isPlayable || file.isImage { Button(file.isImage ? "Open" : "Play") { library.open = file } }
        Button("Save a Copy…") { library.saveCopy(file) }
        if file.isVideo {
            Button(file.thumbnail == nil ? "Add Thumbnail…" : "Change Thumbnail…") { library.chooseThumbnail(for: file) }
            if file.thumbnail != nil { Button("Remove Thumbnail") { Task { await library.setThumbnail(nil, for: file) } } }
        }
        if library.positions[file.id] != nil { Button("Forget Position") { library.forgetPosition(file) } }
        Divider()
        Button("Delete…", role: .destructive) { library.deleting = [file] }
    }
}

struct MoreMenu: View {
    let file: LibraryFile
    var body: some View {
        Menu { FileActions(file: file) } label: { Label("More", systemImage: "ellipsis").frame(width: 36, height: 36).contentShape(.circle) }
            .labelStyle(.iconOnly).menuIndicator(.hidden).menuStyle(.button).buttonStyle(.plain)
            .fixedSize()
            .help("Thumbnail and more")
    }
}

/// The picture fills the card, with the title and how long is left written along its foot.
struct MovieCard: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    @State private var hovering = false
    @State private var duration: Double?

    var body: some View {
        let position = library.positions[file.id]
        let chosen = library.selected.contains(file.id)
        Button { if library.selecting { library.toggle(file) } else { library.open = file } } label: {
            ArtworkImage(file: file)
                .aspectRatio(Theme.card.width / Theme.card.height, contentMode: .fit)
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: 0.45), .init(color: .black.opacity(0.75), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(file.title).font(.system(size: 15, weight: .semibold)).lineLimit(1).padding(.trailing, 12)
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill").font(.system(size: 9))
                            if let position { ProgressLine(fraction: position.fraction).frame(width: 28) }
                            Text(position.map { WatchPosition.text($0.duration - $0.seconds) } ?? duration.map(WatchPosition.text) ?? file.formattedSize)
                                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        }
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(height: 32)
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 14).padding(.bottom, 2)
                }
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .overlay { RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(.white.opacity(chosen ? 1 : hovering ? 0.45 : 0.1), lineWidth: chosen ? 2 : 1) }
                .overlay(alignment: .topTrailing) { if library.selecting { SelectionMark(on: chosen) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) { if !library.selecting { MoreMenu(file: file).foregroundStyle(.white.opacity(0.85)) } }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .contextMenu { FileActions(file: file) }
        .help(file.name)
        .accessibilityLabel(library.selecting ? file.title : "Play \(file.title)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .task(id: file) { duration = await library.artwork.artwork(for: file)?.duration }
    }
}

struct PhotoTile: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    @State private var hovering = false
    var body: some View {
        let chosen = library.selected.contains(file.id)
        Button { if library.selecting { library.toggle(file) } else { library.open = file } } label: {
            ArtworkImage(file: file).aspectRatio(1, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(chosen ? 1 : hovering ? 0.35 : 0), lineWidth: chosen ? 2 : 1) }
                .overlay(alignment: .topTrailing) { if library.selecting { SelectionMark(on: chosen) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu { FileActions(file: file) }
        .help(file.name)
        .accessibilityLabel(library.selecting ? file.title : "Open \(file.title)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A row that runs off the edge of the window, with arrows in the margins to page through it.
private struct Shelf<Content: View>: View {
    let title: String
    let height: CGFloat
    var more: (() -> Void)?
    @ViewBuilder let content: Content
    @State private var place = ScrollPosition(edge: .leading)
    @State private var span = Span()
    @State private var hovering = false
    private struct Span: Equatable { var x = 0.0, page = 0.0, end = 0.0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if let more {
                    Button(action: more) {
                        HStack(spacing: 6) {
                            Text(title)
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                } else { Text(title) }
            }
            .font(.system(size: 17, weight: .bold))
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, Theme.gutter)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 20) { content }.scrollTargetLayout().frame(height: height)
            }
            .contentMargins(.horizontal, Theme.gutter, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.never)
            .scrollPosition($place)
            .onScrollGeometryChange(for: Span.self) { geometry in
                let x = geometry.contentOffset.x + geometry.contentInsets.leading
                let page = geometry.containerSize.width - geometry.contentInsets.leading - geometry.contentInsets.trailing
                return Span(x: x, page: page, end: geometry.contentSize.width - page)
            } action: { _, new in span = new }
            .overlay(alignment: .leading) { arrow("Previous", "chevron.compact.left", to: span.x - span.page, shown: span.x > 1) }
            .overlay(alignment: .trailing) { arrow("Next", "chevron.compact.right", to: span.x + span.page, shown: span.x < span.end - 1) }
        }
        .onHover { hovering = $0 }
    }

    private func arrow(_ label: String, _ icon: String, to x: Double, shown: Bool) -> some View {
        Button { withAnimation(.easeOut(duration: 0.35)) { place.scrollTo(x: min(max(x, 0), span.end)) } } label: {
            Image(systemName: icon).font(.system(size: 30, weight: .medium)).frame(width: Theme.gutter, height: height).contentShape(.rect)
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .opacity(shown && hovering ? 1 : 0).disabled(!shown)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .accessibilityLabel(label)
    }
}

struct HomeView: View {
    @Environment(Library.self) private var library
    @Binding var section: Section?

    /// What was left unfinished comes first, then the newest films.
    private var featured: [LibraryFile] {
        let playable = library.inProgress.filter(\.isVideo).prefix(1) + library.movies.filter { library.positions[$0.id] == nil }
        let pictured = playable.filter { !$0.needsMPV || $0.thumbnail != nil }
        return Array((pictured.isEmpty ? Array(playable) : Array(pictured)).prefix(8))
    }

    var body: some View {
        GeometryReader { window in
            let full = window.size.height + window.safeAreaInsets.top
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    if !featured.isEmpty { Hero(files: featured).frame(height: max(full * 0.83, 460)).padding(.bottom, -16) }
                    if !library.inProgress.isEmpty {
                        Shelf(title: "Continue Watching", height: Theme.card.height) {
                            ForEach(library.inProgress) { MovieCard(file: $0).frame(width: Theme.card.width) }
                        }
                    }
                    if !library.movies.isEmpty {
                        Shelf(title: "Recently Added", height: Theme.card.height, more: { section = .recent }) {
                            ForEach(library.movies.prefix(12)) { MovieCard(file: $0).frame(width: Theme.card.width) }
                        }
                    }
                    if !library.photos.isEmpty {
                        Shelf(title: "Photos", height: 177, more: { section = .photos }) {
                            ForEach(library.photos.prefix(16)) { PhotoTile(file: $0).frame(width: 177) }
                        }
                    }
                }
                .padding(.top, featured.isEmpty ? 72 : 0)
                .padding(.bottom, 40)
            }
            .ignoresSafeArea(edges: .top)
        }
        .overlay {
            if library.movies.isEmpty && library.photos.isEmpty {
                EmptyShelf(title: "No Movies or Photos Yet", detail: "Your other uploads are in Files")
            }
        }
    }
}

/// One film at a time across the top of the page. It turns only when asked.
private struct Hero: View {
    @Environment(Library.self) private var library
    let files: [LibraryFile]
    @State private var shown: LibraryFile.ID?
    @State private var hovering = false

    private var index: Int { files.firstIndex { $0.id == shown } ?? 0 }

    var body: some View {
        let file = files[index]
        ZStack { ArtworkImage(file: file).id(file.id).transition(.opacity) }
            .backgroundExtensionEffect()
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: .black.opacity(0.8), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                HeroText(file: file).id(file.id).transition(.opacity).padding(.leading, Theme.gutter).padding(.bottom, Theme.gutter)
            }
            .overlay(alignment: .bottom) { if files.count > 1 { dots } }
            .overlay { if files.count > 1 { HStack { arrow(-1, "Previous", "left"); Spacer(); arrow(1, "Next", "right") } } }
            .onHover { hovering = $0 }
    }

    private func turn(to new: Int) {
        withAnimation(.easeInOut(duration: 0.35)) { shown = files[(new + files.count) % files.count].id }
    }

    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(Array(files.enumerated()), id: \.element.id) { at, file in
                Button { turn(to: at) } label: {
                    Circle().fill(.white.opacity(at == index ? 1 : 0.4)).frame(width: 8, height: 8).frame(width: 16, height: 24).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(file.title)
                .accessibilityAddTraits(at == index ? .isSelected : [])
            }
        }
        .padding(.bottom, 12)
    }

    private func arrow(_ by: Int, _ label: String, _ side: String) -> some View {
        Button { turn(to: index + by) } label: {
            Image(systemName: "chevron.compact.\(side)").font(.system(size: 32, weight: .medium)).frame(width: Theme.gutter, height: 64).contentShape(.rect)
        }
        .buttonStyle(.plain).foregroundStyle(.white.opacity(hovering ? 0.9 : 0.5))
        .accessibilityLabel(label)
    }
}

private struct HeroText: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    @State private var duration: Double?

    var body: some View {
        let position = library.positions[file.id]
        let badge = position != nil ? "Continue Watching" : file.modified > .now.addingTimeInterval(-14 * 86_400) ? "Recently Added" : nil
        VStack(alignment: .leading, spacing: 8) {
            if let badge {
                Text(badge).font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8).frame(height: 20)
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.25)) }
            }
            Text(file.title)
                .font(.system(size: 52, weight: .bold)).tracking(-0.8)
                .lineLimit(2).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Text(["Movie", duration.map(WatchPosition.text), file.formattedSize, file.format].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.85)).monospacedDigit()
            HStack(spacing: 12) {
                Button { library.open = file } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                        if let position {
                            Capsule().fill(Theme.ink.opacity(0.25)).frame(width: 40, height: 4)
                                .overlay(alignment: .leading) { Capsule().fill(Theme.ink).frame(width: max(40 * position.fraction, 4)) }
                            Text(position.timeLeft)
                        } else { Text("Play") }
                    }
                    .frame(minWidth: 120)
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityLabel(position == nil ? "Play" : "Resume")
                MoreMenu(file: file).glassEffect(.regular.interactive(), in: .circle)
            }
            .padding(.top, 12)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: 560, alignment: .leading)
        .task(id: file) { duration = await library.artwork.artwork(for: file)?.duration }
    }
}

private struct PageTitle: View {
    let title: String
    let count: Int
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(count, format: .number).font(.system(size: 16)).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

private struct MovieGrid: View {
    let files: [LibraryFile]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 248, maximum: 360), spacing: 20)], alignment: .leading, spacing: 20) {
            ForEach(files) { MovieCard(file: $0) }
        }
    }
}

private struct PhotoGrid: View {
    let files: [LibraryFile]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 152, maximum: 240), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(files) { PhotoTile(file: $0) }
        }
    }
}

struct MoviesView: View {
    @Environment(Library.self) private var library
    var body: some View {
        if library.movies.isEmpty {
            EmptyShelf(title: "No Movies Yet", detail: "Drop one anywhere in this window")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PageTitle(title: "Movies", count: library.movies.count)
                    MovieGrid(files: library.movies)
                }
                .padding(Theme.gutter)
            }
        }
    }
}

struct PhotosView: View {
    @Environment(Library.self) private var library
    var body: some View {
        if library.photos.isEmpty {
            EmptyShelf(title: "No Photos Yet", detail: "Drop some anywhere in this window")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PageTitle(title: "Photos", count: library.photos.count)
                    PhotoGrid(files: library.photos)
                }
                .padding(Theme.gutter)
            }
        }
    }
}

struct RecentView: View {
    @Environment(Library.self) private var library
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                Text("Recently Added").font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader).padding(.bottom, -16)
                if !library.movies.isEmpty { MovieGrid(files: Array(library.movies.prefix(24))) }
                if !library.photos.isEmpty { PhotoGrid(files: Array(library.photos.prefix(48))) }
            }
            .padding(Theme.gutter)
        }
        .overlay {
            if library.movies.isEmpty && library.photos.isEmpty {
                EmptyShelf(title: "No Movies or Photos Yet", detail: "Your other uploads are in Files")
            }
        }
    }
}

struct SearchView: View {
    @Environment(Library.self) private var library
    @Binding var query: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Movies, photos and files", text: $query).textFieldStyle(.plain).focused($focused)
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 16))
            .padding(.horizontal, 16).frame(height: 44)
            .glassEffect(.regular, in: .capsule)
            .frame(maxWidth: 560)
            .padding(.horizontal, Theme.gutter).padding(.top, 16)
            results.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { focused = true }
    }

    @ViewBuilder private var results: some View {
        let blank = query.trimmingCharacters(in: .whitespaces).isEmpty
        let found = blank ? library.files.filter { $0.isVideo || $0.isImage } : library.search(query)
        let movies = found.filter(\.isVideo), photos = found.filter(\.isImage), rest = found.filter { !$0.isVideo && !$0.isImage }
        if found.isEmpty {
            if !blank { ContentUnavailableView.search(text: query) }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    if !movies.isEmpty { group("Movies", movies.count) { MovieGrid(files: movies) } }
                    if !photos.isEmpty { group("Photos", photos.count) { PhotoGrid(files: photos) } }
                    if !rest.isEmpty {
                        group("Files", rest.count) {
                            ForEach(rest) { file in
                                HStack(spacing: 12) {
                                    Image(systemName: file.icon).frame(width: 20).foregroundStyle(.secondary)
                                    Text(file.name).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    if file.isAudio { Button("Play") { library.open = file } }
                                    Button("Save a copy") { library.saveCopy(file) }
                                }
                                .frame(height: 32)
                            }
                        }
                    }
                }
                .padding(Theme.gutter)
            }
        }
    }
    private func group(_ title: String, _ count: Int, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 16) { PageTitle(title: title, count: count); content() }
    }
}

struct FilesView: View {
    @Environment(Library.self) private var library
    let files: [LibraryFile]
    @State private var order = [KeyPathComparator(\LibraryFile.modified, order: .reverse)]

    var body: some View {
        @Bindable var library = library
        VStack(alignment: .leading, spacing: 16) {
            PageTitle(title: "Files", count: files.count).padding(.horizontal, Theme.gutter).padding(.top, Theme.gutter)
            Table(files.sorted(using: order), selection: $library.selected, sortOrder: $order) {
                TableColumn("Name", value: \.name) { file in
                    HStack(spacing: 10) {
                        Image(systemName: file.icon).frame(width: 20).foregroundStyle(.secondary)
                        Text(file.name).lineLimit(1).truncationMode(.middle)
                    }
                }
                TableColumn("Kind", value: \.format) { Text($0.format).foregroundStyle(.secondary) }.width(72)
                TableColumn("Size", value: \.size) {
                    Text($0.formattedSize).monospacedDigit().foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
                }.width(88)
                TableColumn("Added", value: \.modified) {
                    Text($0.modified, format: .dateTime.day().month(.abbreviated).year()).monospacedDigit().foregroundStyle(.secondary)
                }.width(112)
            }
            .contextMenu(forSelectionType: LibraryFile.ID.self) { ids in
                if ids.count > 1 {
                    Button("Delete \(ids.count) Files…", role: .destructive) { library.deleting = files.filter { ids.contains($0.id) } }
                } else if let file = files.first(where: { ids.contains($0.id) }) { FileActions(file: file) }
            } primaryAction: { ids in
                guard let file = files.first(where: { ids.contains($0.id) }) else { return }
                if file.isPlayable || file.isImage { library.open = file } else { library.saveCopy(file) }
            }
            .scrollContentBackground(.hidden)
            .tableStyle(.inset)
            .alternatingRowBackgrounds(.disabled)
            .padding(.horizontal, 16)
        }
    }
}
