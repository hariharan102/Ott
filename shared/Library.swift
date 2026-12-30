import Foundation
import Observation
import UniformTypeIdentifiers

struct WatchPosition: Codable, Equatable {
    var seconds: Double
    var duration: Double
    var watched: Date
    var fraction: Double { duration > 0 ? min(seconds / duration, 1) : 0 }
    var timeLeft: String { WatchPosition.text(duration - seconds) + " left" }

    static func text(_ seconds: Double) -> String {
        seconds < 60 ? "\(max(Int(seconds), 0))s"
            : Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

struct Transfer: Identifiable {
    let id = UUID()
    let label: String
    var fraction = 0.0
    var takesThumbnail = false
    var thumbnail: Data?
}

/// A file waiting in the upload sheet.
struct StagedUpload: Identifiable {
    let id = UUID()
    let url: URL
    var thumbnail: Data?
    var isVideo: Bool { Self.isVideo(url) }

    static func isVideo(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
            || ["mkv", "webm", "avi", "flv", "wmv", "ogv", "ts", "m2ts"].contains(url.pathExtension.lowercased())
    }
}

@MainActor @Observable
final class Library {
    enum Phase { case opening, offline, signedOut, ready }

    let api: any LibraryService
    let artwork: ArtworkStore
    private(set) var phase = Phase.opening
    private(set) var email = ""
    private(set) var files: [LibraryFile] = []
    /// Whether this person may upload, change and delete. The server decides; the screens only follow.
    private(set) var manages = false
    private(set) var positions: [String: WatchPosition]
    private(set) var transfers: [Transfer] = []
    var staged: [StagedUpload] = []
    var selecting = false { didSet { if !selecting { selected = [] } } }
    var selected: Set<LibraryFile.ID> = []
    /// Files waiting for the person to confirm that they should go.
    var deleting: [LibraryFile] = []
    var message: String?
    var open: LibraryFile?

    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    private static let positionsKey = "WatchPositions"

    init(api: any LibraryService = CloudAPI.configured() ?? LibraryAPI()) {
        self.api = api
        artwork = ArtworkStore(api: api)
        let saved = UserDefaults.standard.data(forKey: Self.positionsKey)
        positions = saved.flatMap { try? JSONDecoder().decode([String: WatchPosition].self, from: $0) } ?? [:]
    }

    var movies: [LibraryFile] { files.filter(\.isVideo) }
    var photos: [LibraryFile] { files.filter(\.isImage) }
    var inProgress: [LibraryFile] {
        files.filter { positions[$0.id] != nil }.sorted { positions[$0.id]!.watched > positions[$1.id]!.watched }
    }

    func search(_ text: String) -> [LibraryFile] {
        let term = text.trimmingCharacters(in: .whitespaces)
        return files.filter { $0.name.localizedStandardContains(term) || $0.title.localizedStandardContains(term) }
    }

    // MARK: Session

    func connect() async {
        phase = .opening
        do {
            email = try await api.currentUser().email
            try await load()
            phase = .ready
        } catch let error as LibraryError where error.needsSignIn {
            phase = .signedOut
        } catch is URLError {
            phase = .offline
        } catch {
            phase = .signedOut
            message = error.localizedDescription
        }
    }

    func signIn(email: String, password: String) async {
        do {
            self.email = try await api.signIn(email: email, password: password).email
            try await load()
            phase = .ready
        } catch is URLError {
            phase = .offline
        } catch { message = error.localizedDescription }
    }

    func signOut() async {
        tasks.values.forEach { $0.cancel() }
        try? await api.signOut()
        api.clearSession()
        await artwork.clear()
        reset()
    }

    func refresh() async {
        guard phase == .ready else { return }
        do { try await load() }
        catch LibraryError.response(403, let reason) {
            // Access was taken away while the app was open.
            await artwork.clear()
            reset()
            message = reason
        } catch { handle(error) }
    }

    private func load() async throws {
        let list = try await api.files()
        files = list.files
        manages = list.manages
    }

    private func reset() {
        manages = false
        open = nil
        staged = []
        selecting = false
        deleting = []
        files = []
        email = ""
        phase = .signedOut
    }

    private func handle(_ error: Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        if (error as? LibraryError)?.needsSignIn == true {
            api.clearSession()
            reset()
            message = "Your session ended. Sign in again."
        } else {
            message = error.localizedDescription
        }
    }

    // MARK: Files in and out

    /// Films stop at a sheet where a thumbnail can be chosen. Anything else uploads straight away.
    func stage(_ urls: [URL]) {
        guard phase == .ready, manages else { return }
        let regular = urls.filter { url in
            url.reading { (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
        }
        if regular.count < urls.count { message = "Folders can't be uploaded. Choose the files inside them." }
        let items = regular.map { StagedUpload(url: $0) }
        if !staged.isEmpty || items.contains(where: \.isVideo) { staged += items } else { upload(items) }
    }

    func uploadStaged() {
        let items = staged
        staged = []
        upload(items)
    }

    private func upload(_ items: [StagedUpload]) {
        for item in items {
            let start = Transfer(label: "Uploading \(item.url.lastPathComponent)", takesThumbnail: item.isVideo, thumbnail: item.thumbnail)
            transfer(start) { [api] report in
                let scoped = item.url.startAccessingSecurityScopedResource()
                defer { if scoped { item.url.stopAccessingSecurityScopedResource() } }
                let id = try await api.upload(item.url, progress: report)
                // Read now, not at the start: a thumbnail may have been added while the film uploaded.
                if let jpeg = self.transfers.first(where: { $0.id == start.id })?.thumbnail {
                    do { try await api.setThumbnail(jpeg, for: id) }
                    catch { self.message = "\(item.url.lastPathComponent) uploaded, but its thumbnail didn't. Add it again from the film's menu." }
                }
                #if os(iOS)
                Desk.discard(item.url)
                #endif
                await self.refresh()
            }
        }
    }

    // MARK: Selecting and deleting

    func toggle(_ file: LibraryFile) {
        if selected.remove(file.id) == nil { selected.insert(file.id) }
    }

    func confirmDeletingSelected() { deleting = files.filter { selected.contains($0.id) } }

    func delete(_ targets: [LibraryFile]) async {
        for file in targets {
            do { try await api.delete(file.id) } catch { handle(error); break }
            await artwork.forget(file)
            forgetPosition(file)
        }
        selecting = false
        await refresh()
    }

    // MARK: Thumbnails

    /// Gives a film that is still uploading its thumbnail.
    func attach(_ jpeg: Data, to id: Transfer.ID) {
        if let index = transfers.firstIndex(where: { $0.id == id }) { transfers[index].thumbnail = jpeg }
        else { message = "That upload has finished. Add the thumbnail from the film's menu." }
    }

    /// Passing nil goes back to a frame from the film.
    func setThumbnail(_ jpeg: Data?, for file: LibraryFile) async {
        do {
            if let jpeg { try await api.setThumbnail(jpeg, for: file.id) } else { try await api.removeThumbnail(for: file.id) }
            await refresh()
        } catch { handle(error) }
    }

    func save(_ file: LibraryFile, to target: URL, then done: @escaping () -> Void) {
        transfer(Transfer(label: "Saving \(file.name)")) { [api] report in
            try await api.save(file, to: target, progress: report)
            done()
        }
    }

    func cancel(_ transfer: Transfer) { tasks[transfer.id]?.cancel() }

    private func transfer(_ item: Transfer, work: @escaping (@escaping @Sendable (Double) -> Void) async throws -> Void) {
        let previous = tasks.values.map { $0 }
        transfers.append(item)
        tasks[item.id] = Task {
            // One at a time, so a batch of large movies does not split the connection.
            for task in previous { await task.value }
            do {
                try Task.checkCancellation()
                try await work { fraction in
                    Task { @MainActor in
                        if let index = self.transfers.firstIndex(where: { $0.id == item.id }) { self.transfers[index].fraction = fraction }
                    }
                }
            } catch { self.handle(error) }
            self.transfers.removeAll { $0.id == item.id }
            self.tasks[item.id] = nil
        }
    }

    // MARK: Watching

    /// Remembers where a film was left. The first seconds and the credits do not count.
    func record(_ file: LibraryFile, seconds: Double, duration: Double) {
        guard seconds.isFinite, duration.isFinite, duration > 0 else { return }
        let fraction = seconds / duration
        if fraction > 0.95 { positions[file.id] = nil }
        else if fraction > 0.01 { positions[file.id] = WatchPosition(seconds: seconds, duration: duration, watched: .now) }
        else { return }
        savePositions()
    }

    func forgetPosition(_ file: LibraryFile) {
        positions[file.id] = nil
        savePositions()
    }

    private func savePositions() {
        UserDefaults.standard.set(try? JSONEncoder().encode(positions), forKey: Self.positionsKey)
    }
}

extension URL {
    /// Files picked on an iPhone can only be read between these two calls. Elsewhere they change nothing.
    func reading<Value>(_ work: () throws -> Value) rethrows -> Value {
        let scoped = startAccessingSecurityScopedResource()
        defer { if scoped { stopAccessingSecurityScopedResource() } }
        return try work()
    }
}
