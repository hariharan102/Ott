import SwiftUI

/// A film's own page, laid out like one on Apple TV.
struct DetailView: View {
    @Environment(Library.self) private var library
    @Environment(Desk.self) private var desk
    @Environment(\.dismiss) private var dismiss
    let file: LibraryFile
    @State private var duration: Double?

    var body: some View {
        // The list may have a newer copy, with another thumbnail.
        let file = library.files.first { $0.id == self.file.id } ?? self.file
        GeometryReader { screen in
            let full = screen.size.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Poster(file: file, height: full * 0.7).overlay(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 18) {
                            FilmHeading(file: file).frame(maxWidth: .infinity)
                            HStack(spacing: 8) {
                                Text(["\(file.modified.formatted(.dateTime.year()))", duration.map(WatchPosition.text)].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 15, weight: .semibold))
                                badge(file.format)
                                badge(file.formattedSize)
                            }
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, Theme.gutter)
                        }
                        .padding(.bottom, 20)
                    }
                    let others = library.movies.filter { $0.id != file.id }
                    if !others.isEmpty {
                        Shelf(title: "More Movies", height: Theme.card.height, more: .movies) {
                            ForEach(others.prefix(12)) { MovieCard(file: $0).frame(width: Theme.card.width) }
                        }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Information").font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
                        fact("File", file.name)
                        fact("Size", file.formattedSize)
                        if let duration { fact("Length", WatchPosition.text(duration)) }
                        fact("Added", file.modified.formatted(date: .long, time: .omitted))
                    }
                    .padding(.horizontal, Theme.gutter)
                }
                .padding(.bottom, 32)
            }
            .ignoresSafeArea(edges: .top)
            .scrollEdgeEffectHidden(true, for: .top)
        }
        .background(Theme.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if library.manages { Button("Save a Copy", systemImage: "square.and.arrow.up") { desk.saveCopy(file, from: library) } } }
        .task(id: file) { duration = await library.artwork.artwork(for: file)?.duration ?? library.positions[file.id]?.duration }
        .onChange(of: library.files) { _, files in if !files.contains(where: { $0.id == file.id }) { dismiss() } }
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .bold)).padding(.horizontal, 5).frame(height: 18)
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.5), lineWidth: 1.2) }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.system(size: 15, weight: .semibold))
            Text(value).font(.system(size: 15)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
