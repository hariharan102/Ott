import PhotosUI
import SwiftUI

/// The iPhone's own file picker. It hands over copies, so songs from iCloud are fetched by the picker and nothing depends on
/// the right to open the originals, which an app inside LiveContainer does not have.
struct FilePicker: UIViewControllerRepresentable {
    let done: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // LiveContainer runs the app under another name, and then the folder for the copies is missing.
        if let name = Bundle.main.bundleIdentifier {
            try? FileManager.default.createDirectory(at: URL.temporaryDirectory.appending(path: name + "-Inbox"), withIntermediateDirectories: true)
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: Intake.types, asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let done: ([URL]) -> Void
        init(done: @escaping ([URL]) -> Void) { self.done = done }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done([]) }
    }
}

/// What a song is called, and its cover. Used before a song is added and whenever it is corrected.
private struct Details: View {
    @Binding var about: About
    @Binding var cover: Data?
    /// The cover the song already has.
    var existing: Song?
    @State private var picked: PhotosPickerItem?
    @State private var unreadable = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            PhotosPicker(selection: $picked, matching: .images) {
                Group {
                    if let cover, let image = UIImage(data: cover) { Image(uiImage: image).resizable().scaledToFill() }
                    else if let existing { Cover(song: existing) }
                    else { PlainSleeve(name: about.album ?? about.title ?? "") }
                }
                .frame(width: 96, height: 96).clipShape(.rect(cornerRadius: 10))
                .overlay(alignment: .bottomTrailing) { Image(systemName: "photo").font(.system(size: 13, weight: .semibold)).foregroundStyle(.black).frame(width: 28, height: 28).background(.white.opacity(0.9), in: .circle).padding(6) }
            }
            .buttonStyle(.plain).accessibilityLabel("Choose a cover")
            VStack(spacing: 0) {
                line("Title", $about.title)
                line("Artist", $about.artist)
                line("Album", $about.album)
                HStack(spacing: 16) {
                    TextField("Track", value: $about.track, format: .number.grouping(.never))
                    TextField("Year", value: $about.year, format: .number.grouping(.never))
                }
                .keyboardType(.numberPad).frame(height: 40)
            }
            .font(.system(size: 16))
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let jpeg = CoverStore.jpeg(from: data) { cover = jpeg } else { unreadable = true }
            }
        }
        .alert("That picture couldn't be read", isPresented: $unreadable) { Button("OK", role: .cancel) {} } message: { Text("Try another one.") }
    }

    private func line(_ name: String, _ value: Binding<String?>) -> some View {
        TextField(name, text: Binding(get: { value.wrappedValue ?? "" }, set: { value.wrappedValue = $0.isEmpty ? nil : $0 }))
            .frame(height: 40).overlay(alignment: .bottom) { Theme.hairline.frame(height: 1) }
    }
}

/// Read from the files. Whatever they got wrong is put right here.
struct AddSheet: View {
    @Environment(Music.self) private var music
    var body: some View {
        @Bindable var music = music
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach($music.staged) { $item in
                        Details(about: $item.about, cover: $item.cover).padding(16).background(Theme.raised, in: .rect(cornerRadius: 20))
                            .overlay(alignment: .topTrailing) {
                                if music.staged.count > 1 {
                                    Button("Leave out \(item.about.title ?? "")", systemImage: "xmark") { Intake.discard(item.url); music.staged.removeAll { $0.id == item.id } }
                                        .labelStyle(.iconOnly).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.quiet).frame(width: 44, height: 44)
                                }
                            }
                    }
                }
                .padding(Theme.gutter)
            }
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(music.staged.count == 1 ? "Add 1 Song" : "Add \(music.staged.count) Songs").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { music.discardStaged() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { music.sendStaged() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct EditSheet: View {
    @Environment(Music.self) private var music
    @Environment(\.dismiss) private var dismiss
    let song: Song
    @State private var about = About()
    @State private var cover: Data?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView { Details(about: $about, cover: $cover, existing: song).padding(16).background(Theme.raised, in: .rect(cornerRadius: 20)).padding(Theme.gutter) }
                .background(Theme.canvas)
                .navigationTitle("Edit Song").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { busy = true; Task { await music.change(song, to: about, cover: cover); dismiss() } }.disabled(busy || about.title == nil)
                    }
                }
        }
        .onAppear { about = song.about }
        .presentationDetents([.medium, .large])
    }
}
