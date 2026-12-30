import AVFoundation
import Foundation

struct LibraryUser: Decodable { let email: String }

enum LibraryError: LocalizedError {
    case response(Int, String), invalidResponse, missingConfiguration

    var errorDescription: String? {
        switch self {
        case .response(_, let message): message
        case .invalidResponse: "The library returned an invalid response."
        case .missingConfiguration: "Set the library server to an HTTPS address or a local address."
        }
    }

    var needsSignIn: Bool {
        if case .response(401, _) = self { return true }
        return false
    }
    var isRefusal: Bool {
        if case .response(403, _) = self { return true }
        return false
    }
}

/// Where a film can be played from.
struct FilmSource {
    let url: URL
    var cookies: [HTTPCookie] = []
    var asset: AVURLAsset { AVURLAsset(url: url, options: cookies.isEmpty ? nil : [AVURLAssetHTTPCookiesKey: cookies]) }
}

/// What is in the library, and whether this person looks after it or only watches.
struct Listing {
    let files: [LibraryFile]
    let manages: Bool
}

/// Accounts, wherever they are kept.
protocol AccountService: Sendable {
    func signIn(email: String, password: String) async throws -> LibraryUser
    /// Nil when the new account must first be confirmed by email.
    func signUp(email: String, password: String) async throws -> LibraryUser?
    func currentUser() async throws -> LibraryUser
    func signOut() async throws
    func clearSession()
}

/// The library behind the screens: the server on this Mac, or the cloud.
protocol LibraryService: AccountService {
    func files() async throws -> Listing
    func source(_ file: LibraryFile) async throws -> FilmSource
    func data(_ file: LibraryFile) async throws -> Data
    func thumbnail(for id: String) async throws -> Data
    func setThumbnail(_ jpeg: Data, for id: String) async throws
    func removeThumbnail(for id: String) async throws
    func upload(_ file: URL, progress: (@Sendable (Double) -> Void)?) async throws -> String
    func save(_ file: LibraryFile, to target: URL, progress: (@Sendable (Double) -> Void)?) async throws
    func delete(_ id: String) async throws
}

/// Refuses redirects, and reports how far one transfer has got.
final class TransferDelegate: NSObject, URLSessionTaskDelegate {
    private let report: (@Sendable (Double) -> Void)?
    private var observation: NSKeyValueObservation?
    init(report: (@Sendable (Double) -> Void)? = nil) { self.report = report }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        guard let report else { return }
        observation = task.progress.observe(\.fractionCompleted) { progress, _ in report(progress.fractionCompleted) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

extension JSONDecoder {
    /// Dates as the library writes them.
    static var library: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            try Date(decoder.singleValueContainer().decode(String.self), strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        }
        return decoder
    }
}

extension FileManager {
    /// Puts a finished download in its place, over whatever was there.
    func place(_ temporary: URL, at target: URL) throws {
        if fileExists(atPath: target.path) { _ = try replaceItemAt(target, withItemAt: temporary) } else { try moveItem(at: temporary, to: target) }
    }
}
