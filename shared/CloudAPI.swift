import Foundation
import Security

/// The library without a server of its own: Supabase signs in, a small function there hands out private links,
/// and files go straight between their storage and this device.
struct CloudAPI: LibraryService {
    /// Films are on the function's first shelf. Music has one of its own.
    enum Shelf: String { case films = "", music = "music/" }
    private let shelf: Shelf
    private let session: CloudSession
    private let network: URLSession

    /// Nil when this copy of the app was built without a project to talk to.
    static func configured(shelf: Shelf = .films) -> CloudAPI? {
        func value(_ key: String) -> String? {
            let found = Bundle.main.object(forInfoDictionaryKey: key) as? String
            #if DEBUG
            return UserDefaults.standard.string(forKey: key) ?? found
            #else
            return found
            #endif
        }
        guard let url = value("LibraryCloudURL").flatMap(URL.init(string:)), let key = value("LibraryCloudKey"), !key.isEmpty else { return nil }
        return CloudAPI(project: url, key: key, shelf: shelf)
    }

    init?(project: URL, key: String, shelf: Shelf = .films) {
        guard project.scheme == "https" || (project.scheme == "http" && project.host == "127.0.0.1") else { return nil }
        self.shelf = shelf
        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.httpShouldSetCookies = false
        network = URLSession(configuration: config, delegate: TransferDelegate(), delegateQueue: nil)
        session = CloudSession(project: project, key: key, network: network)
    }

    // MARK: Session

    func signIn(email: String, password: String) async throws -> LibraryUser { try await session.signIn(email: email, password: password) }
    func signUp(email: String, password: String) async throws -> LibraryUser? { try await session.signUp(email: email, password: password) }
    func currentUser() async throws -> LibraryUser { try await session.user() }
    func signOut() async throws { await session.signOut() }
    func clearSession() { CloudSession.forget() }

    // MARK: Requests

    func ask<Value: Decodable>(_ method: String, _ route: String, _ query: [String: String] = [:], body: Data? = nil, type: String = "application/json") async throws -> Value {
        do { return try await askOnce(method, route, query, body: body, type: type) }
        catch let error as LibraryError where error.needsSignIn {
            // A renewed sign-in settles it, unless the account really is signed out.
            try await session.renew()
            return try await askOnce(method, route, query, body: body, type: type)
        }
    }

    private func askOnce<Value: Decodable>(_ method: String, _ route: String, _ query: [String: String], body: Data?, type: String) async throws -> Value {
        var request = try await session.request("functions/v1/library/" + shelf.rawValue + route, query: query)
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

    func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await network.data(from: url)
        try checkStorage(response)
        return data
    }

    func setThumbnail(_ jpeg: Data, for id: String) async throws { let _: Done = try await ask("PUT", "thumbnail", ["id": id], body: jpeg, type: "image/jpeg") }
    func removeThumbnail(for id: String) async throws { let _: Done = try await ask("DELETE", "thumbnail", ["id": id]) }
    func delete(_ id: String) async throws { let _: Done = try await ask("DELETE", "file", ["id": id]) }

    func save(_ file: LibraryFile, to target: URL, progress: (@Sendable (Double) -> Void)?) async throws {
        let (temporary, response) = try await network.download(from: source(file).url, delegate: TransferDelegate(report: progress))
        defer { try? FileManager.default.removeItem(at: temporary) }
        try checkStorage(response)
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
                try checkStorage(response)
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
        try checkStorage(response)
    }

    private func put(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = 300
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        return request
    }

    /// The storage answers in XML, which would mean nothing on screen.
    private func checkStorage(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw LibraryError.invalidResponse }
        switch status {
        case 200..<300: return
        case 403 where shelf == .films: throw LibraryError.response(status, "Backblaze refused this. Your daily download cap may be used up: see Caps & Alerts on its website.")
        case 404: throw LibraryError.response(status, "File not found.")
        default: throw LibraryError.response(status, "The storage didn't answer properly (\(status)). Please try again.")
        }
    }

    private struct FileList: Decodable { let files: [LibraryFile]; let admin: Bool }
    private struct Link: Decodable { let url: URL }
    struct Done: Decodable { let ok: Bool }
    private struct NewFile: Encodable { let name: String; let size: Int }
    private struct Plan: Decodable { let id: String; let partSize: Int; let uploadId: String?; let urls: [URL] }
    private struct Finished: Encodable { let id: String; let name: String; let uploadId: String; let tags: [String]? }
}
