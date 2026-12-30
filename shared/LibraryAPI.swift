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
}

/// The library through the server on this Mac.
struct LibraryAPI: LibraryService {
    let baseURL: URL?
    private let session: URLSession

    /// `defaults write local.personallibrary.mac LibraryServer https://…` points the app at another server.
    static var configuredURL: URL? {
        let override = UserDefaults.standard.string(forKey: "LibraryServer")
        return URL(string: override ?? Bundle.main.object(forInfoDictionaryKey: "LibraryAPIBaseURL") as? String ?? "")
    }

    init(baseURL: URL? = configuredURL) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.httpCookieStorage = .shared
        session = URLSession(configuration: config, delegate: TransferDelegate(), delegateQueue: nil)
    }

    private func request(_ route: String, query: [URLQueryItem] = [], method: String = "GET") throws -> URLRequest {
        guard let baseURL, let host = baseURL.host, baseURL.user == nil, baseURL.password == nil,
              baseURL.scheme == "https" || (baseURL.scheme == "http" && ["127.0.0.1", "localhost"].contains(host)),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw LibraryError.missingConfiguration
        }
        let origin = "\(components.scheme ?? "")://\(host)" + (components.port.map { ":\($0)" } ?? "")
        components.path = route
        components.queryItems = query.isEmpty ? nil : query
        // URLComponents leaves "+" alone, and the server would read it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw LibraryError.missingConfiguration }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if method != "GET" { request.setValue(origin, forHTTPHeaderField: "Origin") }
        return request
    }

    func signIn(email: String, password: String) async throws -> LibraryUser {
        var request = try request("/api/login", method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["email": email, "password": password])
        return try await json(Session.self, request).user
    }

    func currentUser() async throws -> LibraryUser { try await json(Session.self, request("/api/session")).user }
    /// On this server everyone has a library of their own.
    func files() async throws -> Listing { Listing(files: try await json(FileList.self, request("/api/files")).files, manages: true) }

    func signOut() async throws {
        defer { clearSession() }
        _ = try await json(Completion.self, request("/api/logout", method: "POST"))
    }

    func clearSession() {
        guard let baseURL else { return }
        for cookie in HTTPCookieStorage.shared.cookies(for: baseURL) ?? [] where cookie.name == "library_session" {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
    }

    func upload(_ file: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws -> String {
        var request = try request("/api/file", query: [.init(name: "name", value: file.lastPathComponent)], method: "PUT")
        request.timeoutInterval = 1800
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.upload(for: request, fromFile: file, delegate: TransferDelegate(report: progress))
        try validate(response, data: data)
        return try JSONDecoder().decode(Uploaded.self, from: data).id
    }

    /// Deletes the original and its thumbnail for good.
    func delete(_ id: String) async throws {
        _ = try await json(Completion.self, request("/api/file", query: [.init(name: "id", value: id)], method: "DELETE"))
    }

    func setThumbnail(_ jpeg: Data, for id: String) async throws {
        var request = try request("/api/thumbnail", query: [.init(name: "id", value: id)], method: "PUT")
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.upload(for: request, from: jpeg)
        try validate(response, data: data)
    }

    func removeThumbnail(for id: String) async throws {
        _ = try await json(Completion.self, request("/api/thumbnail", query: [.init(name: "id", value: id)], method: "DELETE"))
    }

    func thumbnail(for id: String) async throws -> Data {
        let (data, response) = try await session.data(for: request("/api/thumbnail", query: [.init(name: "id", value: id)]))
        try validate(response, data: data)
        return data
    }

    func data(_ file: LibraryFile) async throws -> Data {
        let (data, response) = try await session.data(for: fileRequest(file))
        try validate(response, data: data)
        return data
    }

    /// Downloads the original, replacing `target`, whose overwrite the save panel has already confirmed.
    func save(_ file: LibraryFile, to target: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        let (temporary, response) = try await session.download(
            for: fileRequest(file, download: true), delegate: TransferDelegate(report: progress))
        defer { try? FileManager.default.removeItem(at: temporary) }
        try validate(response, data: Data())
        try FileManager.default.place(temporary, at: target)
    }

    func source(_ file: LibraryFile) async throws -> FilmSource {
        guard let url = try fileRequest(file).url else { throw LibraryError.missingConfiguration }
        return FilmSource(url: url, cookies: HTTPCookieStorage.shared.cookies(for: url) ?? [])
    }

    private func fileRequest(_ file: LibraryFile, download: Bool = false) throws -> URLRequest {
        var query = [URLQueryItem(name: "id", value: file.id), URLQueryItem(name: "name", value: file.name)]
        if download { query.append(.init(name: "download", value: "1")) }
        return try request("/api/file", query: query)
    }

    private func json<Value: Decodable>(_ type: Value.Type, _ request: URLRequest) async throws -> Value {
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder.library.decode(type, from: data)
    }

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let result = response as? HTTPURLResponse else { throw LibraryError.invalidResponse }
        guard (200..<300).contains(result.statusCode) else {
            let error = try? JSONDecoder().decode(ServiceError.self, from: data)
            throw LibraryError.response(result.statusCode, error?.error ?? "The library request failed (\(result.statusCode)).")
        }
    }

    private struct Session: Decodable { let user: LibraryUser }
    private struct FileList: Decodable { let files: [LibraryFile] }
    private struct Uploaded: Decodable { let id: String }
    private struct Completion: Decodable { let ok: Bool }
    private struct ServiceError: Decodable { let error: String }
}
