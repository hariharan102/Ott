import CoreTransferable
import PhotosUI
import SwiftUI

/// What the iPhone's own pickers and share sheet are busy with.
@MainActor @Observable
final class Desk {
    enum ThumbnailTarget: Equatable { case file(LibraryFile), staged(StagedUpload.ID), transfer(Transfer.ID) }
    struct Copy: Identifiable { let id = UUID(); let url: URL }

    var choosingFiles = false
    var choosingMedia = false
    var choosingThumbnail = false
    var thumbnailTarget: ThumbnailTarget?
    var copy: Copy?

    nonisolated static let folder = URL.temporaryDirectory.appending(path: "Library")

    func chooseThumbnail(for target: ThumbnailTarget) {
        thumbnailTarget = target
        choosingThumbnail = true
    }

    /// Downloads the original, then offers to save or send it.
    func saveCopy(_ file: LibraryFile, from library: Library) {
        guard let target = try? Self.place(named: file.name) else { return }
        library.save(file, to: target) { self.copy = Copy(url: target) }
    }

    nonisolated static func place(named name: String) throws -> URL {
        let own = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        return own.appending(path: (name as NSString).lastPathComponent)
    }

    nonisolated static func discard(_ url: URL) {
        let own = url.deletingLastPathComponent()
        if own.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL { try? FileManager.default.removeItem(at: own) }
    }

    nonisolated static func clearLeftovers() { try? FileManager.default.removeItem(at: folder) }
}

/// A photo or film from the photo library, as the original file.
private struct PickedMedia: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie, importing: copied)
        FileRepresentation(importedContentType: .image, importing: copied)
    }
    private static func copied(_ received: ReceivedTransferredFile) throws -> PickedMedia {
        let target = try Desk.place(named: received.file.lastPathComponent)
        try FileManager.default.copyItem(at: received.file, to: target)
        return PickedMedia(url: target)
    }
}

struct UploadMenu: View {
    @Environment(Desk.self) private var desk
    var body: some View {
        Menu("Upload", systemImage: "arrow.up") {
            Button("Choose Files", systemImage: "folder") { desk.choosingFiles = true }
            Button("Photo Library", systemImage: "photo.on.rectangle") { desk.choosingMedia = true }
        }
    }
}

/// Everything that opens from the desk, once for the whole library.
struct DeskPresentations: ViewModifier {
    @Environment(Library.self) private var library
    @Environment(Desk.self) private var desk
    @State private var media: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        @Bindable var desk = desk
        content
            .fileImporter(isPresented: $desk.choosingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { library.stage(urls) }
            }
            .photosPicker(isPresented: $desk.choosingMedia, selection: $media, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
            .onChange(of: media) { _, items in
                guard !items.isEmpty else { return }
                media = []
                Task {
                    var urls: [URL] = []
                    for item in items { if let picked = try? await item.loadTransferable(type: PickedMedia.self) { urls.append(picked.url) } }
                    if urls.count < items.count { library.message = "\(items.count - urls.count) of them couldn't be read from your photo library." }
                    library.stage(urls)
                }
            }
            .thumbnailPicker(staged: false)
            .sheet(isPresented: Binding(get: { !library.staged.isEmpty }, set: { if !$0 { library.staged.forEach { Desk.discard($0.url) }; library.staged = [] } })) { UploadSheet() }
            .sheet(item: $desk.copy) { copy in ShareSheet(url: copy.url).presentationDetents([.medium, .large]).onDisappear { Desk.discard(copy.url) } }
    }
}

extension View {
    /// The picker sits in whichever screen is in front: the upload sheet, or the library behind it.
    func thumbnailPicker(staged: Bool) -> some View { modifier(ThumbnailPicker(staged: staged)) }
}

private struct ThumbnailPicker: ViewModifier {
    @Environment(Library.self) private var library
    @Environment(Desk.self) private var desk
    let staged: Bool
    @State private var picked: PhotosPickerItem?

    private var mine: Bool { if case .staged = desk.thumbnailTarget { staged } else { !staged } }

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: Binding(get: { desk.choosingThumbnail && mine }, set: { if mine { desk.choosingThumbnail = $0 } }), selection: $picked, matching: .images)
            .onChange(of: picked) { _, item in
                guard let item, let target = desk.thumbnailTarget else { return }
                picked = nil
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self), let jpeg = ArtworkStore.thumbnailData(from: data) else {
                        library.message = "That picture couldn't be read. Try another one."
                        return
                    }
                    switch target {
                    case .file(let file): await library.setThumbnail(jpeg, for: file)
                    case .transfer(let id): library.attach(jpeg, to: id)
                    case .staged(let id): if let index = library.staged.firstIndex(where: { $0.id == id }) { library.staged[index].thumbnail = jpeg }
                    }
                }
            }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// A 16:9 space for a thumbnail: the picture, or an invitation to add one.
struct ThumbnailSlot: View {
    let jpeg: Data?
    var body: some View {
        Color.clear
            .overlay {
                if let jpeg, let image = UIImage(data: jpeg) { Image(uiImage: image).resizable().scaledToFill() }
                else { Theme.raised.overlay { Image(systemName: "photo.badge.plus").foregroundStyle(.secondary) } }
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline) }
            .contentShape(.rect)
    }
}

private struct UploadSheet: View {
    @Environment(Library.self) private var library
    @Environment(Desk.self) private var desk

    var body: some View {
        @Bindable var library = library
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Thumbnails are optional. You can also add one while a film uploads, or later from its menu.").foregroundStyle(.secondary)
                    ForEach($library.staged) { row($0) }
                }
                .padding(Theme.gutter)
            }
            .navigationTitle("Add Thumbnails").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { library.staged.forEach { Desk.discard($0.url) }; library.staged = [] }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(library.staged.count == 1 ? "Upload" : "Upload \(library.staged.count)") { library.uploadStaged() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .thumbnailPicker(staged: true)
    }

    private func row(_ item: Binding<StagedUpload>) -> some View {
        let file = item.wrappedValue, name = file.url.lastPathComponent
        return HStack(spacing: 14) {
            if file.isVideo {
                Button { desk.chooseThumbnail(for: .staged(file.id)) } label: { ThumbnailSlot(jpeg: file.thumbnail) }
                    .buttonStyle(.plain).frame(width: 128, height: 72)
                    .accessibilityLabel("Choose a thumbnail for \(name)")
            } else {
                Image(systemName: "doc").foregroundStyle(.secondary).frame(width: 128, height: 72)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(file.isVideo ? LibraryFile.movieTitle(name) : name).font(.headline).lineLimit(2)
                if file.isVideo {
                    HStack(spacing: 16) {
                        Button(file.thumbnail == nil ? "Choose Picture" : "Change") { desk.chooseThumbnail(for: .staged(file.id)) }
                        if file.thumbnail != nil { Button("Remove") { item.wrappedValue.thumbnail = nil } }
                    }
                    .font(.subheadline)
                }
            }
        }
    }
}
