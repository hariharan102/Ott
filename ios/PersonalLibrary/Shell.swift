import SwiftUI

/// A page with one kind of thing on it.
enum Collection: String, CaseIterable, Hashable {
    case watching = "Continue Watching", recent = "Recently Added", movies = "Movies", photos = "Photos", audio = "Audio", files = "Files"
    var icon: String {
        switch self {
        case .watching: "play.circle"
        case .recent: "clock"
        case .movies: "film"
        case .photos: "photo.on.rectangle"
        case .audio: "waveform"
        case .files: "folder"
        }
    }
    @MainActor func files(in library: Library) -> [LibraryFile] {
        switch self {
        case .watching: library.inProgress
        case .recent: library.files.filter { $0.isVideo || $0.isImage }
        case .movies: library.movies
        case .photos: library.photos
        case .audio: library.files.filter(\.isAudio)
        case .files: library.manages ? library.files : []  // for a viewer it would only repeat the movies
        }
    }
}

struct LibraryShell: View {
    enum Page: String { case home = "Home", movies = "Movies", photos = "Photos", library = "Library", search = "Search" }
    @Environment(Library.self) private var library
    @State private var page = Self.initial
    @State private var path = Paths()

    var body: some View {
        TabView(selection: $page) {
            Tab("Home", systemImage: "house", value: .home) { stack(.home) { HomeView() } }
            Tab("Movies", systemImage: "film", value: .movies) { stack(.movies) { CollectionView(kind: .movies) } }
            Tab("Photos", systemImage: "photo.on.rectangle", value: .photos) { stack(.photos) { CollectionView(kind: .photos) } }
                .hidden(!library.manages)
            Tab("Library", systemImage: "rectangle.stack", value: .library) { stack(.library) { LibraryView() } }
            Tab("Search", systemImage: "magnifyingglass", value: .search) { stack(.search) { SearchView() } }
        }
        .tabViewBottomAccessory(isEnabled: !library.transfers.isEmpty) { TransferBar() }
        .onChange(of: page) { library.selecting = false }
        .onChange(of: library.manages) { _, manages in if !manages, page == .photos { page = .home } }
        #if DEBUG
        .task {
            if let name = ProcessInfo.processInfo.environment["LIBRARY_TEST_PAGE"], let file = library.files.first(where: { $0.name == name }) { path[page].append(file) }
            if ProcessInfo.processInfo.environment["LIBRARY_TEST_SELECT"] != nil { library.selecting = true; library.selected = Set(library.movies.prefix(2).map(\.id)) }
        }
        #endif
        .onChange(of: library.transfers.isEmpty) { _, none in UIApplication.shared.isIdleTimerDisabled = !none }
        .modifier(DeskPresentations())
        .alert(deleteTitle, isPresented: Binding(get: { !library.deleting.isEmpty }, set: { if !$0 { library.deleting = [] } })) {
            Button("Delete", role: .destructive) { [targets = library.deleting] in Task { await library.delete(targets) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This removes \(library.deleting.count == 1 ? "it" : "them") from your storage for good. It can't be undone.") }
    }

    private func stack(_ name: Page, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack(path: $path[name]) {
            content()
                .navigationDestination(for: LibraryFile.self) { DetailView(file: $0) }
                .navigationDestination(for: Collection.self) { CollectionView(kind: $0) }
        }
    }

    private var deleteTitle: String {
        library.deleting.count == 1 ? "Delete “\(library.deleting[0].title)”?" : "Delete \(library.deleting.count) files?"
    }

    private static var initial: Page {
        #if DEBUG
        ProcessInfo.processInfo.environment["LIBRARY_TEST_SECTION"].flatMap(Page.init) ?? .home
        #else
        .home
        #endif
    }
}

/// Where each tab has got to.
private struct Paths {
    private var all: [LibraryShell.Page: NavigationPath] = [:]
    subscript(page: LibraryShell.Page) -> NavigationPath { get { all[page] ?? NavigationPath() } set { all[page] = newValue } }
}

struct AccountMenu: View {
    @Environment(Library.self) private var library
    var body: some View {
        Menu {
            Section(library.manages ? "\(library.email) (admin)" : library.email) { Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") { Task { await library.signOut() } } }
        } label: {
            Text(library.email.prefix(1).uppercased()).font(.system(size: 17, weight: .semibold))
        }
        .accessibilityLabel("Account")
    }
}

/// What is uploading or saving, just above the tabs.
private struct TransferBar: View {
    @Environment(Library.self) private var library
    @Environment(Desk.self) private var desk
    var body: some View {
        if let item = library.transfers.first {
            HStack(spacing: 12) {
                if item.takesThumbnail {
                    Button { desk.chooseThumbnail(for: .transfer(item.id)) } label: { ThumbnailSlot(jpeg: item.thumbnail).frame(width: 50, height: 28) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.thumbnail == nil ? "Add a thumbnail" : "Change the thumbnail")
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(library.transfers.count > 1 ? "\(item.label) (+\(library.transfers.count - 1))" : item.label).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(item.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.system(size: 13, weight: .medium))
                    ProgressLine(fraction: item.fraction)
                }
                Button("Cancel", systemImage: "xmark") { library.cancel(item) }.labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 32, height: 32)
            }
            .padding(.horizontal, 16)
        }
    }
}
