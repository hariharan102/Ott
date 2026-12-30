import AVFoundation
import XCTest
#if os(iOS)
@testable import PersonalLibrary
#else
@testable import PersonalLibraryMac
#endif

final class LibraryTests: XCTestCase {
    func testMovieTitles() {
        XCTAssertEqual(LibraryFile.movieTitle("The.Long.Night.2024.1080p.WEB-DL.x264.mkv"), "The Long Night")
        XCTAssertEqual(LibraryFile.movieTitle("Blade_Runner_2049_(2017)_2160p.mp4"), "Blade Runner 2049")
        XCTAssertEqual(LibraryFile.movieTitle("2012 1080p.mp4"), "2012")
        XCTAssertEqual(LibraryFile.movieTitle("Beach 2024 with family.mov"), "Beach 2024 with family")
        XCTAssertEqual(LibraryFile.movieTitle("IMG_4021.MOV"), "IMG 4021")
        XCTAssertEqual(LibraryFile.movieTitle("1080p.mp4"), "1080p")
    }

    func testSubtitleFiles() throws {
        let srt = "\u{FEFF}1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>First</i> line\r\nand second\r\n\r\n2\r\n01:00:00,000 --> 01:00:01,000\r\nLater\r\n"
        let first = try XCTUnwrap(Subtitles(data: Data(srt.utf8)))
        XCTAssertEqual(first.text(at: 1.5), "First line\nand second")
        XCTAssertNil(first.text(at: 2.5))
        XCTAssertEqual(first.text(at: 3600.5), "Later")
        let vtt = try XCTUnwrap(Subtitles(text: "WEBVTT\n\nintro\n00:01.000 --> 00:02.000 align:start\nTom &amp; Ann\n"))
        XCTAssertEqual(vtt.text(at: 1), "Tom & Ann")
        XCTAssertNotNil(Subtitles(data: "1\n00:00:01,000 --> 00:00:02,000\nCafé\n".data(using: .windowsCP1252)!))
        XCTAssertNil(Subtitles(text: "not subtitles"))
    }

    /// Needs the test backend, with a "Two Languages.mp4" that has two audio and two subtitle tracks.
    @MainActor
    func testPlayer() async throws {
        let library = Library(api: LibraryAPI(baseURL: URL(string: "http://localhost:8791")))
        await library.signIn(email: "one@example.test", password: "local-fixture-password")
        let file = try XCTUnwrap(library.files.first { $0.name == "Two Languages.mp4" })
        let saved = ["AudioLanguage", "SubtitleLanguage"].map { ($0, UserDefaults.standard.string(forKey: $0)) }
        defer {
            for (key, value) in saved { UserDefaults.standard.set(value, forKey: key) }
            try? FileManager.default.removeItem(at: Subtitles.stored(for: file.id))
        }
        saved.forEach { UserDefaults.standard.removeObject(forKey: $0.0) }

        let engine = AppleEngine(asset: try await library.api.source(file).asset)
        let model = PlayerModel(engine: engine, id: file.id)
        await model.load(from: 5)
        XCTAssertFalse(model.failed)
        XCTAssertEqual(model.time, 5)
        XCTAssertEqual(model.audio.map(\.language), ["en", "ta"])
        XCTAssertEqual(model.subtitles.count, 2)
        XCTAssertNil(model.chosenSubtitle)

        model.muted = true
        model.play()
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertTrue(model.playing)
        XCTAssertGreaterThan(model.time, 5.3)
        model.pause()

        model.seek(to: 10); model.skip(10); model.skip(10); model.skip(-10)
        XCTAssertEqual(model.time, 20)
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertEqual(engine.player.currentTime().seconds, 20, accuracy: 0.6)
        model.skip(-100); XCTAssertEqual(model.time, 0)
        model.skip(1000); XCTAssertLessThanOrEqual(model.time, model.duration)

        model.choose(audio: model.audio[1])
        model.choose(subtitle: model.subtitles[1])
        let item = try XCTUnwrap(engine.player.currentItem)
        let groups = (try await item.asset.loadMediaSelectionGroup(for: .audible)!, try await item.asset.loadMediaSelectionGroup(for: .legible)!)
        XCTAssertEqual(item.currentMediaSelection.selectedMediaOption(in: groups.0), groups.0.options[1])
        XCTAssertEqual(item.currentMediaSelection.selectedMediaOption(in: groups.1), groups.1.options[model.subtitles[1].id])

        XCTAssertFalse(model.add(subtitles: Data("nothing here".utf8)))
        XCTAssertTrue(model.add(subtitles: Data("1\n00:00:00,000 --> 00:00:09,000\nHello\n".utf8)))
        model.seek(to: 3)
        XCTAssertEqual(model.addedLine, "Hello")
        XCTAssertNil(item.currentMediaSelection.selectedMediaOption(in: groups.1))

        model.layer.bounds = CGRect(x: 0, y: 0, width: 1000, height: 500)
        model.zoom(by: 2)
        model.move(by: CGSize(width: 9000, height: -9000))
        XCTAssertEqual(model.pan, CGSize(width: 500, height: -250))
        model.zoom(by: 100); XCTAssertEqual(model.zoom, 5)
        model.zoom(to: 0.2); XCTAssertEqual(model.zoom, 1); XCTAssertEqual(model.pan, .zero)
        model.stop()

        // The next film opens in the languages picked last.
        let again = PlayerModel(engine: AppleEngine(asset: try await library.api.source(file).asset), id: file.id)
        await again.load(from: nil)
        XCTAssertEqual(again.chosenAudio?.language, "ta")
        XCTAssertNotNil(again.chosenSubtitle)
        again.stop()
        await library.signOut()
    }

    func testTrackNames() {
        XCTAssertEqual(["eng", "fre", "ta-IN", "und", nil].map { MPVEngine.language($0) }, ["en", "fr", "ta", nil, nil])
        XCTAssertEqual(MPVEngine.name(title: nil, language: "ta", number: 2, forced: false), "Tamil")
        XCTAssertEqual(MPVEngine.name(title: "Dolby 5.1", language: "en", number: 1, forced: false), "English (Dolby 5.1)")
        XCTAssertEqual(MPVEngine.name(title: "English SDH", language: "en", number: 1, forced: true), "English SDH (forced)")
        XCTAssertEqual(MPVEngine.name(title: nil, language: nil, number: 3, forced: false), "Track 3")
    }

    /// Needs the test backend, with a "Two Languages.mkv" made like the MP4.
    @MainActor
    func testMKV() async throws {
        let library = Library(api: LibraryAPI(baseURL: URL(string: "http://localhost:8791")))
        await library.signIn(email: "one@example.test", password: "local-fixture-password")
        let file = try XCTUnwrap(library.files.first { $0.name == "Two Languages.mkv" })
        XCTAssertTrue(file.needsMPV)
        let saved = ["AudioLanguage", "SubtitleLanguage"].map { ($0, UserDefaults.standard.string(forKey: $0)) }
        defer { for (key, value) in saved { UserDefaults.standard.set(value, forKey: key) } }
        UserDefaults.standard.set("ta", forKey: "AudioLanguage")
        UserDefaults.standard.removeObject(forKey: "SubtitleLanguage")
        let url = try await library.api.source(file).url
        func until(_ what: String, _ met: () -> Bool) async throws {
            for _ in 0..<100 where !met() { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertTrue(met(), what)
        }

        let engine = MPVEngine(url: url, cookies: try await library.api.source(file).cookies)
        let model = PlayerModel(engine: engine, id: file.id)
        await model.load(from: 5)
        XCTAssertFalse(model.failed)
        XCTAssertEqual(model.time, 5)
        XCTAssertGreaterThan(model.duration, 30)
        XCTAssertEqual(model.audio.map(\.name), ["English (Dolby 5.1)", "Tamil"])
        XCTAssertEqual(model.subtitles.map(\.language), ["en", "ta"])
        XCTAssertEqual(model.chosenAudio?.language, "ta")  // chosen in an MP4 earlier
        XCTAssertNil(model.chosenSubtitle)
        XCTAssertFalse(model.canFloat)

        model.muted = true
        model.play()
        try await until("It plays on from where it was left") { model.playing && model.time > 5.3 && model.time < 12 }
        // The picture has its full size before any window shows it, and only its place changes with the window.
        let drawn = engine.drawnSize(), picture = try XCTUnwrap(model.layer.sublayers?.first)
        XCTAssertGreaterThanOrEqual(drawn.width, 1280)
        XCTAssertEqual(drawn, picture.bounds.size)
        model.layer.bounds = CGRect(x: 0, y: 0, width: 640, height: 640)
        XCTAssertEqual(picture.frame.width, 640, accuracy: 1)
        XCTAssertLessThan(picture.frame.height, 640)
        model.fills = true
        XCTAssertEqual(picture.frame.height, 640, accuracy: 1)
        XCTAssertGreaterThan(picture.frame.width, 640)
        model.pause()
        try await until("It pauses") { !model.playing }
        model.seek(to: 10); model.skip(10); model.skip(10); model.skip(-10)
        XCTAssertEqual(model.time, 20)
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(model.time, 20, accuracy: 0.2)
        model.seek(to: model.duration - 0.5)
        model.play()
        try await until("It stops at the end") { !model.playing && model.time > model.duration - 1 }
        model.togglePlay()
        try await until("It starts over") { model.playing && model.time < 5 && model.time > 0.1 }
        model.stop()

        // Without the sign-in cookie it says so instead of waiting.
        let refused = PlayerModel(engine: MPVEngine(url: url, cookies: []), id: file.id)
        await refused.load(from: nil)
        XCTAssertTrue(refused.failed)
        refused.stop()
        await library.signOut()
    }

    /// Needs the test backend on port 8791; see the README.
    @MainActor
    func testLibraryAgainstTestBackend() async throws {
        let api = LibraryAPI(baseURL: URL(string: "http://localhost:8791"))
        api.clearSession()
        let library = Library(api: api)
        await library.connect()
        XCTAssertEqual(library.phase, .signedOut, "Start the test backend first.")

        await library.signIn(email: "one@example.test", password: "wrong")
        XCTAssertEqual(library.phase, .signedOut)
        XCTAssertNotNil(library.message)
        library.message = nil
        await library.signIn(email: "one@example.test", password: "local-fixture-password")
        XCTAssertEqual(library.phase, .ready)

        let movie = try XCTUnwrap(library.movies.first { $0.format == "MP4" })
        let asset = try await api.source(movie).asset
        let duration = try await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frame = try await generator.image(at: CMTime(seconds: duration / 2, preferredTimescale: 600))
        XCTAssertEqual(frame.actualTime.seconds, duration / 2, accuracy: 0.1)

        library.record(movie, seconds: 1, duration: 1000)
        XCTAssertNil(library.positions[movie.id])
        library.record(movie, seconds: 400, duration: 1000)
        XCTAssertEqual(library.positions[movie.id]?.fraction, 0.4)
        XCTAssertEqual(library.inProgress.first, movie)
        library.record(movie, seconds: 990, duration: 1000)
        XCTAssertNil(library.positions[movie.id])

        let name = "a+b & ü \(UUID()).mkv", original = Data("round trip".utf8)
        let source = FileManager.default.temporaryDirectory.appending(path: name)
        let copy = FileManager.default.temporaryDirectory.appending(path: "copy-" + name)
        defer { for url in [source, copy] { try? FileManager.default.removeItem(at: url) } }
        try original.write(to: source)
        let uploadedID = try await api.upload(source)
        await library.refresh()
        let uploaded = try XCTUnwrap(library.files.first { $0.id == uploadedID })
        for _ in 0..<2 {  // the second time replaces an existing file
            try await api.save(uploaded, to: copy)
            XCTAssertEqual(try Data(contentsOf: copy), original)
        }

        // A thumbnail: chosen later, shown, refused when it is not a picture, and removed.
        let png = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).png")
        defer { try? FileManager.default.removeItem(at: png) }
        let red = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        red.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        red.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        let target = CGImageDestinationCreateWithURL(png as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(target, red.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        let jpeg = try XCTUnwrap(ArtworkStore.thumbnailData(from: png))
        func current() throws -> LibraryFile { try XCTUnwrap(library.files.first { $0.id == movie.id }) }

        await library.setThumbnail(jpeg, for: movie)
        XCTAssertNil(library.message)
        XCTAssertNotNil(try current().thumbnail)
        let shown = await library.artwork.artwork(for: try current())
        XCTAssertEqual(shown?.image.width, 64)
        do { try await api.setThumbnail(Data("not a picture".utf8), for: movie.id); XCTFail("Only JPEG is accepted.") }
        catch LibraryError.response(let status, _) { XCTAssertEqual(status, 415) }
        do { try await api.setThumbnail(jpeg, for: UUID().uuidString); XCTFail("The file must exist.") }
        catch LibraryError.response(let status, _) { XCTAssertEqual(status, 404) }
        await library.setThumbnail(nil, for: try current())
        XCTAssertNil(try current().thumbnail)
        let frameAgain = await library.artwork.artwork(for: try current())
        XCTAssertNotEqual(frameAgain?.image.width, 64)

        // A thumbnail chosen in the upload sheet travels with the film.
        let film = FileManager.default.temporaryDirectory.appending(path: "Staged \(UUID()).mkv")
        defer { try? FileManager.default.removeItem(at: film) }
        try original.write(to: film)
        library.stage([film])
        XCTAssertEqual(library.staged.count, 1)
        library.staged[0].thumbnail = jpeg
        library.uploadStaged()
        for _ in 0..<100 where !library.transfers.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNotNil(library.files.first { $0.name == film.lastPathComponent }?.thumbnail)

        // Deleting takes only what was selected, with its thumbnail.
        let staged = try XCTUnwrap(library.files.first { $0.name == film.lastPathComponent })
        let before = library.files.count
        library.selecting = true
        library.toggle(staged)
        library.toggle(uploaded)
        library.confirmDeletingSelected()
        XCTAssertEqual(Set(library.deleting.map(\.id)), [staged.id, uploaded.id])
        await library.delete(library.deleting)
        XCTAssertNil(library.message)
        XCTAssertEqual(library.files.count, before - 2)
        XCTAssertFalse(library.selecting)
        XCTAssertTrue(library.selected.isEmpty)
        do { _ = try await api.thumbnail(for: staged.id); XCTFail("The thumbnail must go too.") }
        catch LibraryError.response(let status, _) { XCTAssertEqual(status, 404) }

        await library.signOut()
        XCTAssertEqual(library.phase, .signedOut)
        XCTAssertTrue(library.files.isEmpty)
        do { _ = try await api.files(); XCTFail("Signed-out requests must not return files.") }
        catch let error as LibraryError { XCTAssertTrue(error.needsSignIn) }
    }
}
