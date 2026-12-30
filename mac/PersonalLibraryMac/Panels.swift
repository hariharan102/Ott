import AppKit
import UniformTypeIdentifiers

/// The Mac's own windows for choosing and saving files.
extension Library {
    func chooseUploads() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.prompt = "Upload"
        panel.message = "Choose films to upload"
        if panel.runModal() == .OK { stage(panel.urls) }
    }

    /// Asks for a picture and returns it ready to upload.
    func pickThumbnail() -> Data? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "Use as Thumbnail"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let jpeg = ArtworkStore.thumbnailData(from: url) else {
            message = "That picture couldn't be read. Try a JPEG, PNG or HEIC."
            return nil
        }
        return jpeg
    }

    func addThumbnail(to transfer: Transfer) {
        if let jpeg = pickThumbnail() { attach(jpeg, to: transfer.id) }
    }

    func chooseThumbnail(for file: LibraryFile) {
        guard let jpeg = pickThumbnail() else { return }
        Task { await setThumbnail(jpeg, for: file) }
    }

    func saveCopy(_ file: LibraryFile) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.name
        guard panel.runModal() == .OK, let target = panel.url else { return }
        save(file, to: target) { NSWorkspace.shared.activateFileViewerSelecting([target]) }
    }
}
