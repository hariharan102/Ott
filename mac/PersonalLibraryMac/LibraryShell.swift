import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case search = "Search", home = "Home", recent = "Recently Added", movies = "Movies", photos = "Photos", files = "Files"
    static let library: [Section] = [.recent, .movies, .photos, .files]
    var id: Self { self }
    var icon: String {
        switch self {
        case .search: "magnifyingglass"
        case .home: "house"
        case .recent: "clock"
        case .movies: "film"
        case .photos: "photo.on.rectangle"
        case .files: "folder"
        }
    }
}

struct LibraryShell: View {
    @Environment(Library.self) private var library
    @State private var section: Section? = Self.initial
    @State private var query = Self.initialQuery
    @State private var dropping = false

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                ForEach([Section.search, .home]) { row($0) }
                SwiftUI.Section("Library") { ForEach(Section.library) { row($0) } }
            }
            .navigationSplitViewColumnWidth(min: 208, ideal: 228, max: 280)
                .safeAreaInset(edge: .bottom) { account }
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.canvas)
                .toolbar {
                    ToolbarSpacer(.flexible)
                    if canSelect {
                        ToolbarItem {
                            Button(library.selecting ? "Done" : "Select") { library.selecting.toggle() }
                        }
                        ToolbarSpacer(.fixed)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Upload files", systemImage: "arrow.up") { library.chooseUploads() }
                            .help("Upload files, or drop them anywhere in this window")
                    }
                }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background { Button("Search") { section = .search }.keyboardShortcut("f").hidden() }
        .onChange(of: section) { library.selecting = false; library.selected = [] }
        .overlay(alignment: .bottom) {
            if library.selecting || !library.selected.isEmpty { SelectionBar(files: selectable).padding(24) }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { !library.deleting.isEmpty }, set: { if !$0 { library.deleting = [] } })) {
            Button("Delete", role: .destructive) { [targets = library.deleting] in Task { await library.delete(targets) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This removes \(library.deleting.count == 1 ? "it" : "them") from your storage for good. It can't be undone.") }
        .overlay(alignment: .bottomTrailing) { TransferList().padding(24) }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.7), lineWidth: 2)
                    .overlay { Text("Drop to upload").font(.title3).padding(20).glassEffect() }
                    .padding(8).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in library.stage(urls); return true } isTargeted: { dropping = $0 }
        .sheet(isPresented: Binding(get: { !library.staged.isEmpty }, set: { if !$0 { library.staged = [] } })) { UploadSheet() }
        #if DEBUG
        .task {
            guard Self.environment["LIBRARY_TEST_SELECT"] != nil else { return }
            library.selecting = true
            library.selected = Set(selectable.prefix(2).map(\.id))
        }
        #endif
        // The viewer covers the window, so the window's own controls step aside for it.
        .toolbarVisibility(library.open == nil ? .automatic : .hidden, for: .windowToolbar)
    }

    private var canSelect: Bool { !selectable.isEmpty && (section == .movies || section == .photos) }
    private var selectable: [LibraryFile] {
        switch section {
        case .movies: library.movies
        case .photos: library.photos
        default: library.files
        }
    }
    private var deleteTitle: String {
        library.deleting.count == 1 ? "Delete “\(library.deleting[0].title)”?" : "Delete \(library.deleting.count) files?"
    }

    @ViewBuilder private var detail: some View {
        if library.files.isEmpty {
            EmptyShelf(title: "Nothing on the shelf yet", detail: "Drop films and photos anywhere in this window")
        } else {
            switch section ?? .home {
            case .search: SearchView(query: $query)
            case .home: HomeView(section: $section)
            case .recent: RecentView()
            case .movies: MoviesView()
            case .photos: PhotosView()
            case .files: FilesView(files: library.files)
            }
        }
    }

    private func row(_ item: Section) -> some View {
        Label(item.rawValue, systemImage: item.icon).font(.system(size: 14)).frame(height: 24).tag(item)
    }

    private var account: some View {
        Menu {
            Button("Sign out") { Task { await library.signOut() } }
        } label: {
            HStack(spacing: 12) {
                Text(library.email.prefix(1).uppercased()).font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 28).background(.white.opacity(0.14), in: .circle)
                Text(library.email).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).frame(height: 56)
    }

    private static var environment: [String: String] {
        #if DEBUG
        ProcessInfo.processInfo.environment
        #else
        [:]
        #endif
    }
    private static var initial: Section { environment["LIBRARY_TEST_SECTION"].flatMap(Section.init) ?? .home }
    private static var initialQuery: String { environment["LIBRARY_TEST_QUERY"] ?? "" }
}

struct EmptyShelf: View {
    @Environment(Library.self) private var library
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 8) {
            HairlineFigure(name: .tin).frame(width: 400, height: 320)
            Text(title).font(.system(size: 24, weight: .medium))
            Text(detail).foregroundStyle(.secondary)
            Button("Upload files") { library.chooseUploads() }.buttonStyle(PrimaryButtonStyle()).padding(.top, 16)
        }
        .padding(32)
    }
}

private struct SelectionBar: View {
    @Environment(Library.self) private var library
    let files: [LibraryFile]
    var body: some View {
        HStack(spacing: 16) {
            Text(library.selected.isEmpty ? "Choose what to delete" : "\(library.selected.count) selected").monospacedDigit()
            Button("Select all") { library.selected = Set(files.map(\.id)) }.disabled(library.selected.count == files.count)
            Button("Delete", systemImage: "trash", role: .destructive) { library.confirmDeletingSelected() }
                .keyboardShortcut(.delete, modifiers: [])
                .disabled(library.selected.isEmpty)
        }
        .buttonStyle(.borderless)
        .font(.system(size: 14, weight: .medium))
        .fixedSize()
        .padding(.horizontal, 20).frame(height: 48)
        .glassEffect(.regular, in: .capsule)
    }
}

/// Marks a card or a photo while things are being selected.
struct SelectionMark: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22)).symbolRenderingMode(.palette)
            .foregroundStyle(on ? Theme.ink : .white, .white)
            .shadow(color: .black.opacity(0.4), radius: 3)
            .padding(10)
    }
}

private struct TransferList: View {
    @Environment(Library.self) private var library
    var body: some View {
        if !library.transfers.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(library.transfers.prefix(3)) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(item.label).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(item.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary)
                            }
                            .font(.callout)
                            ProgressLine(fraction: item.fraction)
                        }
                        if item.takesThumbnail {
                            Button { library.addThumbnail(to: item) } label: { ThumbnailSlot(jpeg: item.thumbnail).frame(width: 64, height: 36) }
                                .buttonStyle(.plain)
                                .help(item.thumbnail == nil ? "Add a thumbnail" : "Change the thumbnail")
                                .accessibilityLabel(item.thumbnail == nil ? "Add a thumbnail" : "Change the thumbnail")
                        }
                        Button("Cancel", systemImage: "xmark") { library.cancel(item) }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
                if library.transfers.count > 3 {
                    Text("\(library.transfers.count - 3) more waiting").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(16).frame(width: 380)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
        }
    }
}
