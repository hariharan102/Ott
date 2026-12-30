import XCTest
@testable import MyMusic

final class MusicTests: XCTestCase {
    private func song(_ id: String, _ about: About?, name: String = "file.mp3", added: Double = 0) -> Song {
        Song(id: id, name: name, size: 1, modified: Date(timeIntervalSince1970: added), thumbnail: nil, cover: nil, song: about)
    }

    func testAlbums() {
        let songs = [
            song("b", About(title: "Second", artist: "Ann", album: "First", track: 2, year: 2020), added: 5),
            song("a", About(title: "Opening", artist: "Ann", album: "first", track: 1)),
            song("c", About(title: "Guest", artist: "Bo", album: "Mixed", track: 1), added: 9),
            song("d", About(title: "Host", artist: "Ann", album: "Mixed", track: 2)),
            song("e", nil, name: "loose.mp3", added: 1),
        ]
        let albums = Album.group(songs)
        XCTAssertEqual(albums.map(\.title), ["Mixed", "first", "Singles"])
        XCTAssertEqual(albums[1].songs.map(\.id), ["a", "b"])
        XCTAssertEqual(albums[1].year, 2020)
        XCTAssertEqual(albums[0].artist, "Various artists")
        XCTAssertEqual(albums[2].songs[0].title, "loose")
        let artists = Artist.group(songs, albums: albums)
        XCTAssertEqual(artists.map(\.name), ["Ann", "Bo"])
        XCTAssertEqual(artists[0].songs.count, 3)
        XCTAssertEqual(artists[0].albums.count, 2)
    }

    func testNames() {
        XCTAssertEqual(Intake.named("03 - Some Band - Their_Song"), About(title: "Their Song", artist: "Some Band", track: 3))
        XCTAssertEqual(Intake.named("99 Red Kites").title, "Red Kites")
        XCTAssertEqual(Intake.named("1999"), About(title: "1999"))
        XCTAssertEqual(Intake.leading("3/12"), 3)
        XCTAssertNil(Intake.leading("0"))
        XCTAssertEqual(Intake.year("2023-05-01"), 2023)
        XCTAssertEqual(Song.clock(61.4), "1:01")
        XCTAssertEqual(Song.clock(3661), "1:01:01")
    }

    /// Needs a folder with one.mp3, two.flac, three.m4a (tagged), "07 - Some Band - No Tags.wav" and fake.mp3.
    private var files: URL { URL(filePath: ProcessInfo.processInfo.environment["MUSIC_FILES"] ?? "/nowhere") }

    func testReadingFiles() async throws {
        let names = ["one.mp3", "two.flac", "three.m4a", "07 - Some Band - No Tags.wav", "fake.mp3"]
        try XCTSkipUnless(FileManager.default.fileExists(atPath: files.appending(path: names[0]).path))
        let found = await Intake.read(names.map { files.appending(path: $0) })
        defer { found.forEach { Intake.discard($0.url) } }
        XCTAssertEqual(found.map(\.about.title), ["Tagged One", "Tagged Two", "Tagged Three", "No Tags"])
        XCTAssertEqual(found.map(\.about.artist), ["Ila Venn", "Ila Venn", "Ila Venn", "Some Band"])
        XCTAssertEqual(found.map(\.about.album), ["New Album", "New Album", "New Album", nil])
        XCTAssertEqual(found.map(\.about.track), [3, 4, 5, 7])
        XCTAssertEqual(found.map(\.about.year), [2023, 2023, 2023, nil])
        XCTAssertEqual(found.map { $0.cover != nil }, [true, true, true, false])
        for song in found { XCTAssertEqual(song.about.seconds ?? 0, 6, accuracy: 0.2) }
    }

    // MARK: Against music/TestSupport/cloud.mjs on port 8793

    private static let project = URL(string: "http://127.0.0.1:8793")!
    @MainActor private func open() -> Music { Music(api: CloudAPI(project: Self.project, key: "sb_publishable_fixture", shelf: .music)) }

    @MainActor
    private func until(_ what: String, _ met: () -> Bool) async throws {
        for _ in 0..<200 where !met() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(met(), what)
    }

    /// A new person makes an account, is let in, and is still in when the app is opened again.
    @MainActor
    func testAccount() async throws {
        let music = open(), email = "new-\(UUID().uuidString.prefix(8).lowercased())@example.test"
        music.account.clearSession()
        await music.connect()
        XCTAssertEqual(music.phase, .signedOut, "Start the test cloud first.")
        await music.signUp(email: email, password: "a long password")
        XCTAssertEqual(music.phase, .ready)
        XCTAssertFalse(music.manages)
        XCTAssertGreaterThan(music.songs.count, 10)

        let again = open()
        await again.connect()
        XCTAssertEqual(again.phase, .ready)
        XCTAssertEqual(again.email, email)

        // No connection is no reason to forget who this is.
        let away = Music(api: CloudAPI(project: URL(string: "http://127.0.0.1:1")!, key: "sb_publishable_fixture", shelf: .music))
        await away.connect()
        XCTAssertEqual(away.phase, .offline)
        await again.connect()
        XCTAssertEqual(again.phase, .ready)

        await again.signOut()
        XCTAssertEqual(again.phase, .signedOut)
        await again.signUp(email: email, password: "a long password")
        XCTAssertEqual(again.message, "There is already an account with this email. Sign in instead.")
        await again.signIn(email: "stranger@example.test", password: "local-fixture-password")
        XCTAssertEqual(again.phase, .waiting)
        await again.signOut()
    }

    @MainActor
    func testAddingChangingAndDeleting() async throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: files.appending(path: "one.mp3").path))
        let music = open()
        await music.signIn(email: "one@example.test", password: "local-fixture-password")
        XCTAssertTrue(music.manages)
        let before = music.songs.count
        await music.stage([files.appending(path: "one.mp3"), files.appending(path: "fake.mp3")])
        XCTAssertEqual(music.staged.count, 1)
        XCTAssertNotNil(music.message)
        music.message = nil
        music.staged[0].about.title = "Put Right"
        music.sendStaged()
        try await until("It arrives") { music.sending.isEmpty && music.songs.count == before + 1 }
        XCTAssertNil(music.message)
        let added = try XCTUnwrap(music.songs.first { $0.title == "Put Right" })
        XCTAssertEqual(added.artist, "Ila Venn")
        let cover = await music.covers.image(for: added)
        XCTAssertNotNil(cover)

        var about = added.about
        about.album = nil
        await music.change(added, to: about, cover: nil)
        let changed = try XCTUnwrap(music.songs.first { $0.id == added.id })
        XCTAssertNil(changed.song?.album)
        XCTAssertEqual(changed.title, "Put Right")
        music.toggleKept(changed)
        XCTAssertEqual(music.favourites.map(\.id), [added.id])
        await music.delete(changed)
        XCTAssertEqual(music.songs.count, before)
        XCTAssertTrue(music.favourites.isEmpty)
        await music.signOut()
    }

    @MainActor
    func testPlaying() async throws {
        let music = open()
        await music.signIn(email: "friend@example.test", password: "local-fixture-password")
        let player = Player(api: music.api, covers: music.covers), album = try XCTUnwrap(music.albums.first { $0.songs.count > 3 })
        player.play(album.songs, at: 1)
        try await until("It plays") { player.playing && player.time > 0.5 }
        XCTAssertEqual(player.current?.id, album.songs[1].id)
        player.seek(to: 10)
        try await until("It goes on from there") { player.time > 10.3 }
        player.previous()  // back to its start
        XCTAssertEqual(player.current?.id, album.songs[1].id)
        player.next()
        XCTAssertEqual(player.current?.id, album.songs[2].id)
        try await until("The next one plays") { player.playing && player.time > 0.3 && player.time < 5 }
        // The end of a song leads to the next, and the last one stops.
        player.seek(to: player.duration - 0.7)
        try await until("It goes on by itself") { player.index == 3 }
        try await until("It plays that") { player.playing && player.time > 0.2 }
        player.toggleShuffle()
        XCTAssertEqual(player.current?.id, album.songs[3].id)
        XCTAssertEqual(Set(player.queue.map(\.id)), Set(album.songs.map(\.id)))
        player.toggleShuffle()
        XCTAssertEqual(player.queue.map(\.id), album.songs.map(\.id))
        // One song put in after this one, and one at the end.
        player.jump(to: 1)
        player.add(music.songs[0], next: true)
        player.add(music.songs[1], next: false)
        XCTAssertEqual(player.queue.map(\.id), album.songs[0...1].map(\.id) + [music.songs[0].id] + album.songs[2...].map(\.id) + [music.songs[1].id])
        player.straight(album.songs)
        XCTAssertEqual(player.current?.id, album.songs[0].id)
        // Paused before it has even arrived, it stays silent, and goes on when asked.
        player.pause()
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(player.playing)
        XCTAssertEqual(player.time, 0)
        player.toggle()
        try await until("It plays after all") { player.playing && player.time > 0.3 }
        player.pause()
        try await until("It pauses") { !player.playing }
        // A song that is deleted while it is on stops.
        player.follow(music.songs.filter { $0.id != player.current?.id })
        XCTAssertNil(player.current)
        await music.signOut()
    }
}
