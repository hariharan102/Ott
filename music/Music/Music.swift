import Foundation
import Observation

/// Songs over the same cloud as the films, on the shelf for music.
extension CloudAPI {
    struct SongList: Decodable { let files: [Song]; let admin: Bool }
    private struct Link: Decodable { let url: URL }

    func songs() async throws -> SongList { try await ask("GET", "files") }
    func link(_ song: Song) async throws -> URL { (try await ask("GET", "link", ["id": song.id, "name": song.name]) as Link).url }
    func describe(_ id: String, as about: About) async throws {
        let _: Done = try await ask("PUT", "about", ["id": id], body: JSONEncoder().encode(about))
    }
}

/// A song on its way to the library.
struct Incoming: Identifiable {
    let id = UUID()
    let url: URL
    var about: About
    var cover: Data?
    var fraction = 0.0
}

@MainActor @Observable
final class Music: Membership {
    @ObservationIgnored let api: CloudAPI?
    @ObservationIgnored let covers: CoverStore
    private(set) var songs: [Song] = [] { didSet { albums = Album.group(songs); artists = Artist.group(songs, albums: albums) } }
    private(set) var albums: [Album] = []
    private(set) var artists: [Artist] = []
    /// Whether this person may add, change and delete. The server decides; the screens only follow.
    private(set) var manages = false
    /// Kept on this iPhone, newest first.
    private(set) var kept: [Song.ID] = UserDefaults.standard.stringArray(forKey: "Kept") ?? []
    /// Albums in the order they were last heard on this iPhone.
    private var heardAlbums: [Album.ID] = UserDefaults.standard.stringArray(forKey: "Heard") ?? []
    var recent: [Album] { heardAlbums.compactMap { id in albums.first { $0.id == id } } }
    func heard(_ song: Song.ID) {
        guard let album = albums.first(where: { $0.songs.contains { $0.id == song } }), heardAlbums.first != album.id else { return }
        heardAlbums = Array(([album.id] + heardAlbums.filter { $0 != album.id }).prefix(20))
        UserDefaults.standard.set(heardAlbums, forKey: "Heard")
    }
    /// Read from their files and waiting to be looked over.
    var staged: [Incoming] = []
    private(set) var sending: [Incoming] = []
    /// What is being read from the chosen files, in words, or nil.
    private(set) var reading: String?
    var deleting: Song?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(api: CloudAPI? = .configured(shelf: .music)) {
        self.api = api
        covers = CoverStore(api: api)
        super.init(account: api ?? Unconfigured())
    }

    var favourites: [Song] { kept.compactMap { id in songs.first { $0.id == id } } }
    func isKept(_ song: Song) -> Bool { kept.contains(song.id) }
    func toggleKept(_ song: Song) {
        if let index = kept.firstIndex(of: song.id) { kept.remove(at: index) } else { kept.insert(song.id, at: 0) }
        UserDefaults.standard.set(kept, forKey: "Kept")
    }

    func search(_ text: String) -> [Song] {
        let term = text.trimmingCharacters(in: .whitespaces)
        return songs.filter { song in [song.title, song.artist, song.song?.album ?? ""].contains { $0.localizedStandardContains(term) } }
    }

    override func load() async throws {
        guard let api else { return }
        let list = try await api.songs()
        songs = list.files
        manages = list.admin
    }

    override func clear() async {
        work?.cancel()
        songs = []; manages = false; staged = []; sending = []; deleting = nil; kept = []; heardAlbums = []
        for key in ["Kept", "Heard"] { UserDefaults.standard.removeObject(forKey: key) }
        await covers.clear()
    }

    // MARK: Adding

    func stage(_ urls: [URL]) async {
        guard manages else { return }
        guard !urls.isEmpty else { return }
        reading = "Reading the songs"
        let found = await Intake.read(urls) { self.reading = "Reading song \($0 + 1) of \(urls.count)" }
        reading = nil
        staged += found
        let left = urls.filter { url in !found.contains { $0.url.lastPathComponent == url.lastPathComponent } }.map(\.lastPathComponent)
        if !left.isEmpty { message = "Left out, because they are not music an iPhone can play: \(left.prefix(4).joined(separator: ", "))\(left.count > 4 ? " and \(left.count - 4) more" : "")." }
    }

    func discardStaged() {
        staged.forEach { Intake.discard($0.url) }
        staged = []
    }

    func sendStaged() {
        sending += staged
        staged = []
        guard work == nil else { return }
        work = Task {
            // One at a time, so a whole album does not split the connection.
            while let next = sending.first, !Task.isCancelled {
                do { try await send(next) } catch { await handle(error) }
                Intake.discard(next.url)
                sending.removeAll { $0.id == next.id }
            }
            work = nil
        }
    }

    private func send(_ item: Incoming) async throws {
        guard let api else { return }
        let id = try await api.upload(item.url) { fraction in
            Task { @MainActor in if let index = self.sending.firstIndex(where: { $0.id == item.id }) { self.sending[index].fraction = fraction } }
        }
        do {
            try await api.describe(id, as: item.about)
            if let cover = item.cover { try await api.setThumbnail(cover, for: id) }
        } catch { message = "\(item.about.title ?? "The song") was added, but not all of its details. Use Edit in its menu." }
        await refresh()
    }

    // MARK: Changing

    func change(_ song: Song, to about: About, cover: Data?) async {
        guard let api else { return }
        do {
            try await api.describe(song.id, as: about)
            if let cover { try await api.setThumbnail(cover, for: song.id) }
            await refresh()
        } catch { await handle(error) }
    }

    func delete(_ song: Song) async {
        guard let api else { return }
        do { try await api.delete(song.id) } catch { await handle(error); return }
        if isKept(song) { toggleKept(song) }
        await refresh()
    }
}

/// Stands in when this copy of the app was built without a library to talk to.
private struct Unconfigured: AccountService {
    private var problem: LibraryError { .response(400, "This copy of the app was built without a library.") }
    func signIn(email: String, password: String) async throws -> LibraryUser { throw problem }
    func signUp(email: String, password: String) async throws -> LibraryUser? { throw problem }
    func currentUser() async throws -> LibraryUser { throw problem }
    func signOut() async throws {}
    func clearSession() {}
}
