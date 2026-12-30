import XCTest
@testable import PersonalLibrary

final class PhoneTests: XCTestCase {
    /// Copies made for uploading or sharing are cleared away, and nothing else is.
    func testLeftovers() throws {
        let mine = try Desk.place(named: "../../a film.mkv"), other = FileManager.default.temporaryDirectory.appending(path: "keep.txt")
        XCTAssertEqual(mine.lastPathComponent, "a film.mkv")
        for url in [mine, other] { try Data("x".utf8).write(to: url) }
        defer { try? FileManager.default.removeItem(at: other) }
        Desk.discard(other)
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
        Desk.discard(mine)
        XCTAssertFalse(FileManager.default.fileExists(atPath: mine.deletingLastPathComponent().path))
    }

    /// The sign-in is only ever sent over a secure connection.
    func testCloudAddress() {
        for (address, allowed) in [("https://project.supabase.co", true), ("http://127.0.0.1:8792", true), ("http://project.supabase.co", false)] {
            XCTAssertEqual(CloudAPI(project: URL(string: address)!, key: "public") != nil, allowed, address)
        }
    }
}
