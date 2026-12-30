import SwiftUI

/// Loads a file's artwork, and shows a plain sign for it when there is none.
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
                    Theme.raised.overlay { Image(systemName: file.icon).font(.system(size: 30, weight: .light)).foregroundStyle(.tertiary) }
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
    @Environment(Desk.self) private var desk
    let file: LibraryFile
    var body: some View {
        if file.isPlayable || file.isImage {
            Button(file.isImage ? "Open" : "Play", systemImage: file.isImage ? "photo" : "play") { library.open = file }
        }
        if library.manages { Button("Save a Copy", systemImage: "square.and.arrow.up") { desk.saveCopy(file, from: library) } }
        if file.isVideo, library.manages {
            Button(file.thumbnail == nil ? "Add Thumbnail" : "Change Thumbnail", systemImage: "photo.badge.plus") { desk.chooseThumbnail(for: .file(file)) }
            if file.thumbnail != nil { Button("Remove Thumbnail", systemImage: "rectangle.slash") { Task { await library.setThumbnail(nil, for: file) } } }
        }
        if library.positions[file.id] != nil { Button("Forget Position", systemImage: "arrow.counterclockwise") { library.forgetPosition(file) } }
        if library.manages {
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { library.deleting = [file] }
        }
    }
}

struct MoreMenu: View {
    let file: LibraryFile
    var size: CGFloat = 44
    var body: some View {
        Menu { FileActions(file: file) } label: {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).frame(width: size, height: size).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More")
    }
}

/// Marks a card or a photo while things are being selected.
struct SelectionMark: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 24)).symbolRenderingMode(.palette)
            .foregroundStyle(on ? Theme.ink : .white, .white)
            .shadow(color: .black.opacity(0.4), radius: 3)
            .padding(10)
    }
}

/// The picture fills the card, with the title and how long is left written along its foot.
/// A film that is under way plays on. Any other opens its own page first.
struct MovieCard: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    var resumes = false
    @State private var duration: Double?

    var body: some View {
        let chosen = library.selected.contains(file.id)
        Group {
            if library.selecting { Button { library.toggle(file) } label: { picture(chosen) } }
            else if resumes || !file.isVideo { Button { library.open = file } label: { picture(false) } }
            else { NavigationLink(value: file) { picture(false) } }
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) { if !library.selecting { MoreMenu(file: file).foregroundStyle(.white.opacity(0.85)) } }
        .contextMenu { if !library.selecting { FileActions(file: file) } }
        .accessibilityLabel(resumes ? "Resume \(file.title)" : file.title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .task(id: file) { duration = await library.artwork.artwork(for: file)?.duration }
    }

    private func picture(_ chosen: Bool) -> some View {
        let position = library.positions[file.id]
        return ArtworkImage(file: file)
            .aspectRatio(Theme.card.width / Theme.card.height, contentMode: .fit)
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: .black.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(file.title).font(.system(size: 16, weight: .semibold)).lineLimit(1).padding(.trailing, 14)
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill").font(.system(size: 10))
                        if let position { ProgressLine(fraction: position.fraction).frame(width: 32) }
                        Text(position.map { WatchPosition.text($0.duration - $0.seconds) } ?? duration.map(WatchPosition.text) ?? file.formattedSize)
                            .font(.system(size: 13, weight: .medium)).monospacedDigit().lineLimit(1)
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(height: 38)
                }
                .foregroundStyle(.white)
                .padding(.leading, 14)
            }
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .overlay { RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(.white.opacity(chosen ? 1 : 0.14), lineWidth: chosen ? 2 : 0.5) }
            .overlay(alignment: .topTrailing) { if library.selecting { SelectionMark(on: chosen) } }
            .contentShape(.rect)
    }
}

struct PhotoTile: View {
    @Environment(Library.self) private var library
    let file: LibraryFile
    var body: some View {
        let chosen = library.selected.contains(file.id)
        Button { if library.selecting { library.toggle(file) } else { library.open = file } } label: {
            ArtworkImage(file: file).aspectRatio(1, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 10))
                .overlay { if chosen { RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: 2) } }
                .overlay(alignment: .topTrailing) { if library.selecting { SelectionMark(on: chosen) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { if !library.selecting { FileActions(file: file) } }
        .accessibilityLabel(library.selecting ? file.title : "Open \(file.title)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct MovieGrid: View {
    let files: [LibraryFile]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 340), spacing: 12)], spacing: 12) { ForEach(files) { MovieCard(file: $0) } }
    }
}

struct PhotoGrid: View {
    let files: [LibraryFile]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 200), spacing: 6)], spacing: 6) { ForEach(files) { PhotoTile(file: $0) } }
    }
}

/// A heading with a grey arrow, and a row that runs off the edge of the screen.
struct Shelf<Content: View>: View {
    let title: String
    let height: CGFloat
    var more: Collection?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if let more {
                    NavigationLink(value: more) {
                        HStack(spacing: 5) {
                            Text(title)
                            Image(systemName: "chevron.right").font(.system(size: 18, weight: .bold)).foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                } else { Text(title) }
            }
            .font(.system(size: 22, weight: .bold))
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, Theme.gutter)
            ScrollView(.horizontal) { LazyHStack(spacing: 12) { content }.scrollTargetLayout().frame(height: height) }
                .contentMargins(.horizontal, Theme.gutter, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.never)
        }
    }
}
