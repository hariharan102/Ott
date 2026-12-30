import Foundation
import Security

/// The library without a server of its own: Supabase signs in, a small function there hands out private links,
/// and films go straight between Backblaze and this device.
struct CloudAPI: LibraryService {
    private let session: CloudSession
    private let network: URLSession

    /// Nil when this copy of the app was built without a project to talk to.
    static func configured() -> CloudAPI? {
        func value(_ key: String) -> String? {
            let found = Bundle.main.object(forInfoDictionaryKey: key) as? String
            #if DEBUG
            return UserDefaults.standard.string(forKey: key) ?? found
            #else
            return found
            #endif
        }
        guard let url = value("LibraryCloudURL").flatMap(URL.init(string:)), let key = value("LibraryCloudKey"), !key.isEmpty else { return nil }
        return CloudAPI(project: url, key: key)
    }

    init?(project: URL, key: String) {
        guard project.scheme == "https" || (project.scheme == "http" && project.host == "127.0.0.1") else { return nil }
        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.httpShouldSetCookies = false
        network = URLSession(configuration: config, delegate: TransferDelegate(), delegateQueue: nil)
        session = CloudSession(project: project, key: key, network: network)
    }

    // MARK: Session

    func signIn(email: String, password: String) async throws -> LibraryUser { try await session.signIn(email: email, password: password) }
    func currentUser() async throws -> LibraryUser { try await session.user() }
    func signOut() async throws { await session.signOut() }
    func clearSession() { CloudSession.forget() }

    // MARK: Requests

    private func ask<Value: Decodable>(_ method: String, _ route: String, _ query: [String: String] = [:], body: Data? = nil, type: String = "application/json") async throws -> Value {
        var request = try await session.request("functions/v1/library/" + route, query: query)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue(type, forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await network.data(for: request)
        try CloudSession.check(response, data)
        return try JSONDecoder.library.decode(Value.self, from: data)
    }

    func files() async throws -> Listing {
        let list: FileList = try await ask("GET", "files")
        return Listing(files: list.files, manages: list.admin)
    }

    func source(_ file: LibraryFile) async throws -> FilmSource {
        FilmSource(url: try await (ask("GET", "link", ["id": file.id, "name": file.name]) as Link).url)
    }

    func data(_ file: LibraryFile) async throws -> Data { try await fetch(source(file).url) }
    func thumbnail(for id: String) async throws -> Data { try await fetch((ask("GET", "thumbnail", ["id": id]) as Link).url) }

    private func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await network.data(from: url)
        try Self.checkStorage(response)
        return data
    }

    func setThumbnail(_ jpeg: Data, for id: String) async throws { let _: Done = try await ask("PUT", "thumbnail", ["id": id], body: jpeg, type: "image/jpeg") }
    func removeThumbnail(for id: String) async throws { let _: Done = try await ask("DELETE", "thumbnail", ["id": id]) }
    func delete(_ id: String) async throws { let _: Done = try await ask("DELETE", "file", ["id": id]) }

    func save(_ file: LibraryFile, to target: URL, progress: (@Sendable (Double) -> Void)?) async throws {
        let (temporary, response) = try await network.download(from: source(file).url, delegate: TransferDelegate(report: progress))
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Self.checkStorage(response)
        try FileManager.default.place(temporary, at: target)
    }

    // MARK: Uploading

    func upload(_ file: URL, progress: (@Sendable (Double) -> Void)?) async throws -> String {
        let name = file.lastPathComponent, size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let plan: Plan = try await ask("POST", "upload", body: JSONEncoder().encode(NewFile(name: name, size: size)))
        do {
            guard let uploadID = plan.uploadId else {
                _ = try await send(from: file, to: plan.urls[0], report: progress)
                return plan.id
            }
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var tags: [String] = []
            for (at, url) in plan.urls.enumerated() {
                try Task.checkCancellation()
                guard let part = try handle.read(upToCount: plan.partSize), !part.isEmpty else { throw LibraryError.invalidResponse }
                let before = Double(at) / Double(plan.urls.count), share = 1 / Double(plan.urls.count)
                tags.append(try await send(part, to: url) { progress?(before + $0 * share) })
            }
            let _: Done = try await ask("POST", "upload/finish", body: JSONEncoder().encode(Finished(id: plan.id, name: name, uploadId: uploadID, tags: tags)))
            return plan.id
        } catch {
            // What was already sent would stay in storage, unseen and paid for.
            if let uploadID = plan.uploadId {
                Task.detached { let _: Done? = try? await self.ask("POST", "upload/stop", body: JSONEncoder().encode(Finished(id: plan.id, name: name, uploadId: uploadID, tags: nil))) }
            }
            throw error
        }
    }

    /// One part, tried again if the connection drops for a moment. Returns the storage's mark for it.
    private func send(_ part: Data, to url: URL, report: @escaping @Sendable (Double) -> Void) async throws -> String {
        for attempt in 1... {
            do {
                let (_, response) = try await network.upload(for: put(url), from: part, delegate: TransferDelegate(report: report))
                try Self.checkStorage(response)
                guard let tag = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "ETag") else { throw LibraryError.invalidResponse }
                return tag
            } catch {
                if attempt == 4 || Task.isCancelled || (error as? URLError)?.code == .cancelled { throw error }
                try await Task.sleep(for: .seconds(attempt * 2))
            }
        }
        throw LibraryError.invalidResponse
    }

    private func send(from file: URL, to url: URL, report: (@Sendable (Double) -> Void)?) async throws {
        let (_, response) = try await network.upload(for: put(url), fromFile: file, delegate: TransferDelegate(report: report))
        try Self.checkStorage(response)
    }

    private func put(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = 300
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        return request
    }

    /// Backblaze answers in XML, which would mean nothing on screen.
    private static func checkStorage(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw LibraryError.invalidResponse }
        switch status {
        case 200..<300: return
        case 403: throw LibraryError.response(status, "Backblaze refused this. Your daily download cap may be used up: see Caps & Alerts on its website.")
        case 404: throw LibraryError.response(status, "File not found.")
        default: throw LibraryError.response(status, "Backblaze didn't answer properly (\(status)). Please try again.")
        }
    }

    private struct FileList: Decodable { let files: [LibraryFile]; let admin: Bool }
    private struct Link: Decodable { let url: URL }
    private struct Done: Decodable { let ok: Bool }
    private struct NewFile: Encodable { let name: String; let size: Int }
    private struct Plan: Decodable { let id: String; let partSize: Int; let uploadId: String?; let urls: [URL] }
    private struct Finished: Encodable { let id: String; let name: String; let uploadId: String; let tags: [String]? }
}

/// The sign-in, kept in the keychain so it lasts between launches, and renewed when it runs out.
private actor CloudSession {
    private struct Tokens: Codable { var access: String, refresh: String, expires: Date, email: String }
    private struct Answer: Decodable {
        struct User: Decodable { let email: String? }
        let access_token: String, refresh_token: String, expires_in: Double, user: User
    }
    private struct Problem: Decodable { let error: String?, msg: String? }

    private let project: URL
    private let key: String
    private let network: URLSession
    private var renewing: Task<Tokens, Error>?

    init(project: URL, key: String, network: URLSession) { self.project = project; self.key = key; self.network = network }

    func signIn(email: String, password: String) async throws -> LibraryUser {
        do { return LibraryUser(email: try await tokens("password", ["email": email, "password": password]).email) }
        catch LibraryError.response(let status, _) where [400, 401, 403, 422].contains(status) {
            throw LibraryError.response(400, "Email or password is incorrect, or your email has not been confirmed.")
        } catch LibraryError.response(429, _) { throw LibraryError.response(429, "Too many sign-in attempts. Try again shortly.") }
    }

    func user() async throws -> LibraryUser { LibraryUser(email: try await current().email) }

    func signOut() async {
        if var request = try? await request("auth/v1/logout", query: ["scope": "local"]) {
            request.httpMethod = "POST"
            _ = try? await network.data(for: request)
        }
        Self.forget()
    }

    func request(_ path: String, query: [String: String] = [:]) async throws -> URLRequest {
        var request = URLRequest(url: address(path, query))
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer " + (try await current().access), forHTTPHeaderField: "Authorization")
        return request
    }

    private func address(_ path: String, _ query: [String: String]) -> URL {
        var parts = URLComponents(url: project.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        // URLComponents leaves "+" alone, and the other side would read it as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }

    private func current() async throws -> Tokens {
        guard let kept = Self.kept() else { throw LibraryError.response(401, "Sign in to open your library.") }
        if kept.expires > .now.addingTimeInterval(60) { return kept }
        // One renewal at a time: each uses up the last one's token.
        if let renewing { return try await renewing.value }
        let task = Task { try await tokens("refresh_token", ["refresh_token": kept.refresh]) }
        renewing = task
        defer { renewing = nil }
        do { return try await task.value }
        catch LibraryError.response(let status, _) where [400, 401, 403].contains(status) {
            Self.forget()
            throw LibraryError.response(401, "Sign in to open your library.")
        }
    }

    private func tokens(_ grant: String, _ body: [String: String]) async throws -> Tokens {
        var request = URLRequest(url: address("auth/v1/token", ["grant_type": grant]))
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await network.data(for: request)
        try Self.check(response, data)
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let new = Tokens(access: answer.access_token, refresh: answer.refresh_token, expires: .now.addingTimeInterval(answer.expires_in), email: answer.user.email ?? "")
        Self.keep(new)
        return new
    }

    static func check(_ response: URLResponse, _ data: Data) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw LibraryError.invalidResponse }
        guard (200..<300).contains(status) else {
            let problem = try? JSONDecoder().decode(Problem.self, from: data)
            throw LibraryError.response(status, problem?.error ?? problem?.msg ?? "The library request failed (\(status)).")
        }
    }

    // MARK: Keychain

    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "Personal Library", kSecAttrAccount: "session"]

    private static func kept() -> Tokens? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess else { return nil }
        return (found as? Data).flatMap { try? JSONDecoder().decode(Tokens.self, from: $0) }
    }

    private static func keep(_ tokens: Tokens) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        SecItemDelete(item as CFDictionary)
        SecItemAdd(item.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
    }

    static func forget() { SecItemDelete(item as CFDictionary) }
}
