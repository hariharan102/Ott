import SwiftUI

/// A 16:9 space for a thumbnail: the picture, or an invitation to add one.
struct ThumbnailSlot: View {
    let jpeg: Data?
    var body: some View {
        Color.clear
            .overlay {
                if let jpeg, let image = NSImage(data: jpeg) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Theme.raised.overlay { Image(systemName: "photo.badge.plus").foregroundStyle(.secondary) }
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline) }
            .contentShape(.rect)
    }
}

struct UploadSheet: View {
    @Environment(Library.self) private var library

    var body: some View {
        @Bindable var library = library
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Add thumbnails").font(.system(size: 24, weight: .medium)).accessibilityAddTraits(.isHeader)
                Text("Optional. You can also add one while a film uploads, or later from its menu.").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 16) { ForEach($library.staged) { row($0) } }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(CGFloat(library.staged.count) * 88 - 16, 336))
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel", role: .cancel) { library.staged = [] }
                    .buttonStyle(.glass).controlSize(.extraLarge).keyboardShortcut(.cancelAction)
                Button(library.staged.count == 1 ? "Upload" : "Upload \(library.staged.count) files") { library.uploadStaged() }
                    .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560)
    }

    private func row(_ item: Binding<StagedUpload>) -> some View {
        let file = item.wrappedValue
        return HStack(spacing: 16) {
            if file.isVideo {
                Button { choose(item) } label: { ThumbnailSlot(jpeg: file.thumbnail) }
                    .buttonStyle(.plain).frame(width: 128, height: 72)
                    .accessibilityLabel("Choose a thumbnail for \(file.url.lastPathComponent)")
            } else {
                Image(systemName: "doc").foregroundStyle(.secondary).frame(width: 128, height: 72)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(file.isVideo ? LibraryFile.movieTitle(file.url.lastPathComponent) : file.url.lastPathComponent)
                    .font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if file.isVideo {
                    HStack(spacing: 8) {
                        Button(file.thumbnail == nil ? "Choose picture" : "Change") { choose(item) }
                        if file.thumbnail != nil { Button("Remove") { item.wrappedValue.thumbnail = nil } }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(height: 72)
    }

    private func choose(_ item: Binding<StagedUpload>) {
        if let jpeg = library.pickThumbnail() { item.wrappedValue.thumbnail = jpeg }
    }
}
