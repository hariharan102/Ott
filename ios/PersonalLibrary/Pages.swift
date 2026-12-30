import SwiftUI

/// Movies of one kind, with selecting and deleting.
struct CollectionView: View {
    @Environment(Library.self) private var library
    let kind: Collection

    var body: some View {
        let files = kind.files(in: library)
        Group {
            if files.isEmpty {
                EmptyShelf(title: "No \(kind.rawValue)", detail: kind == .watching ? "Films you start will wait for you here." : library.manages ? "What you upload will appear here." : "They will appear here when they are added.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    MovieGrid(files: files).padding(.horizontal, Theme.gutter).padding(.vertical, 12)
                }
                .refreshable { await library.refresh() }
            }
        }
        .background(Theme.canvas)
        .navigationTitle(kind.rawValue)
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            if !files.isEmpty, library.manages {
                ToolbarItem(placement: .topBarTrailing) { Button(library.selecting ? "Done" : "Select") { withAnimation { library.selecting.toggle() } } }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            if !library.selecting, library.manages { ToolbarItem(placement: .topBarTrailing) { UploadMenu() } }
            if library.selecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("All") { library.selected = Set(files.map(\.id)) }.disabled(library.selected.count == files.count)
                    Spacer()
                    Text(library.selected.isEmpty ? "Choose what to delete" : "\(library.selected.count) selected").monospacedDigit().fixedSize()
                    Spacer()
                    Button("Delete", systemImage: "trash", role: .destructive) { library.confirmDeletingSelected() }.disabled(library.selected.isEmpty)
                }
            }
        }
        .toolbarVisibility(library.selecting ? .hidden : .automatic, for: .tabBar)
        .onDisappear { library.selecting = false }
    }
}

struct LibraryView: View {
    @Environment(Library.self) private var library
    var body: some View {
        let shown = Collection.allCases.filter { !$0.files(in: library).isEmpty }
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(spacing: 0) {
                    ForEach(shown, id: \.self) { kind in
                        NavigationLink(value: kind) {
                            HStack(spacing: 14) {
                                Image(systemName: kind.icon).font(.system(size: 20)).foregroundStyle(.tint).frame(width: 30)
                                Text(kind.rawValue).font(.system(size: 20))
                                Spacer()
                                Text(kind.files(in: library).count, format: .number).foregroundStyle(.secondary).monospacedDigit()
                                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.tertiary)
                            }
                            .frame(height: 52).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) { Theme.hairline.frame(height: 0.5).padding(.leading, 44) }
                    }
                }
                let recent = Array(library.movies.prefix(10))
                if !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Recently Added").font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
                        MovieGrid(files: recent)
                    }
                }
            }
            .padding(.horizontal, Theme.gutter).padding(.vertical, 8)
        }
        .refreshable { await library.refresh() }
        .overlay { if shown.isEmpty { EmptyShelf(title: "Your Library Is Empty", detail: library.manages ? "Films you upload will appear here." : "Movies will appear here when they are added.") } }
        .background(Theme.canvas)
        .navigationTitle("Library")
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

struct SearchView: View {
    @Environment(Library.self) private var library
    @State private var query = ""

    var body: some View {
        let blank = query.trimmingCharacters(in: .whitespaces).isEmpty
        let found = blank ? [] : library.search(query)
        ScrollView {
            if blank {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(Collection.allCases.filter { !$0.files(in: library).isEmpty }, id: \.self) { CategoryTile(kind: $0) }
                }
                .padding(.horizontal, Theme.gutter).padding(.vertical, 12)
            } else {
                MovieGrid(files: found).padding(Theme.gutter)
            }
        }
        .overlay { if !blank && found.isEmpty { ContentUnavailableView.search(text: query) } }
        .background(Theme.canvas)
        .navigationTitle("Search")
        .toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Movies")
        .autocorrectionDisabled()
    }
}

/// A picture from the library in one strong colour, as Apple TV shows its genres.
private struct CategoryTile: View {
    @Environment(Library.self) private var library
    let kind: Collection
    private var colours: [Color] {
        switch kind {
        case .watching: [.purple, .indigo]
        case .recent: [.orange, .red]
        case .movies: [.pink, .purple]
        }
    }
    var body: some View {
        let cover = kind.files(in: library).first { $0.thumbnail != nil || !$0.needsMPV }
        NavigationLink(value: kind) {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    if let cover { ArtworkImage(file: cover).grayscale(1).overlay { LinearGradient(colors: colours, startPoint: .top, endPoint: .bottom).blendMode(.overlay) } }
                    else { LinearGradient(colors: colours, startPoint: .topLeading, endPoint: .bottomTrailing) }
                }
                .overlay { LinearGradient(colors: colours, startPoint: .top, endPoint: .bottom).opacity(0.35) }
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) { Text(kind.rawValue).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).multilineTextAlignment(.leading).padding(10) }
                .clipShape(.rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
