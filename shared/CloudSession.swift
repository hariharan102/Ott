import Foundation
import Security

/// The sign-in with Supabase. It has no end date: it is kept on this device and renewed for as long as nobody signs out.
actor CloudSession {
    private struct Tokens: Codable { var access: String, refresh: String, expires: Date, email: String }
    private struct Answer: Decodable {
        struct User: Decodable { let email: String? }
        let access_token: String, refresh_token: String, expires_in: Double, user: User
    }
    private struct Problem: Decodable { let error: String?, msg: String?, error_code: String? }

    private let project: URL
    private let key: String
    private let network: URLSession
    private var renewing: Task<Tokens, Error>?

    init(project: URL, key: String, network: URLSession) { self.project = project; self.key = key; self.network = network }

    func signIn(email: String, password: String) async throws -> LibraryUser {
        do { return LibraryUser(email: try await tokens("token", ["grant_type": "password"], ["email": email, "password": password])?.email ?? email) }
        catch LibraryError.response(401, _) { throw Self.wrongKey }
        catch LibraryError.response(let status, _) where [400, 403, 422].contains(status) {
            throw LibraryError.response(400, "Email or password is incorrect, or your email has not been confirmed.")
        } catch LibraryError.response(429, _) { throw LibraryError.response(429, "Too many sign-in attempts. Try again shortly.") }
    }

    /// Nil when Supabase wants the email confirmed first.
    func signUp(email: String, password: String) async throws -> LibraryUser? {
        do { return try await tokens("signup", [:], ["email": email, "password": password]).map { LibraryUser(email: $0.email) } }
        catch LibraryError.response(401, _) { throw Self.wrongKey }
        catch LibraryError.response(429, _) { throw LibraryError.response(429, "Too many new accounts right now. Try again in an hour.") }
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
        guard let kept = Self.kept() else { throw Self.signedOut }
        return kept.expires > .now.addingTimeInterval(60) ? kept : try await renew(kept)
    }

    @discardableResult
    private func renew(_ kept: Tokens) async throws -> Tokens {
        // One renewal at a time: each uses up the last one's token.
        if let renewing { return try await renewing.value }
        let task = Task {
            guard let new = try await tokens("token", ["grant_type": "refresh_token"], ["refresh_token": kept.refresh]) else { throw LibraryError.invalidResponse }
            return new
        }
        renewing = task
        defer { renewing = nil }
        do { return try await task.value }
        // These two mean the sign-in was ended. Anything else is trouble that passes, and the sign-in stays.
        catch LibraryError.response(let status, _) where [400, 403].contains(status) {
            Self.forget()
            throw Self.signedOut
        } catch LibraryError.response(401, _) { throw Self.wrongKey }
    }

    @discardableResult
    func renew() async throws -> LibraryUser {
        guard let kept = Self.kept() else { throw Self.signedOut }
        return LibraryUser(email: try await renew(kept).email)
    }

    private static let signedOut = LibraryError.response(401, "Sign in to open your library.")
    /// Said apart from a wrong password, which it was once taken for.
    private static let wrongKey = LibraryError.response(400, "This copy of the app can't reach the library. Its Supabase address or key is wrong.")

    /// Asks for tokens and keeps them. Nil when the answer is an account without any.
    private func tokens(_ route: String, _ query: [String: String], _ body: [String: String]) async throws -> Tokens? {
        var request = URLRequest(url: address("auth/v1/" + route, query))
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await network.data(for: request)
        try Self.check(response, data)
        if route == "signup", (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["access_token"] == nil { return nil }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let new = Tokens(access: answer.access_token, refresh: answer.refresh_token, expires: .now.addingTimeInterval(answer.expires_in), email: answer.user.email ?? "")
        try Self.keep(new)
        return new
    }

    static func check(_ response: URLResponse, _ data: Data) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw LibraryError.invalidResponse }
        guard (200..<300).contains(status) else {
            let problem = try? JSONDecoder().decode(Problem.self, from: data)
            let said: String? = switch problem?.error_code {
            case "user_already_exists", "email_exists": "There is already an account with this email. Sign in instead."
            case "weak_password": "That password is too easy to guess. Try a longer one."
            case "email_address_invalid", "validation_failed": "That email address doesn't look right."
            default: problem?.error ?? problem?.msg
            }
            throw LibraryError.response(status, said ?? "The library request failed (\(status)).")
        }
    }

    // MARK: Keeping it

    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "Personal Library", kSecAttrAccount: "session"]
    private static let file = URL.applicationSupportDirectory.appending(path: "\(Bundle.main.bundleIdentifier ?? "library")/session")

    private static func kept() -> Tokens? {
        var data = try? Data(contentsOf: file)
        #if os(iOS)
        var found: CFTypeRef?
        if SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess { data = found as? Data }
        #endif
        return data.flatMap { try? JSONDecoder().decode(Tokens.self, from: $0) }
    }

    /// In the keychain on an iPhone. In a file only this person can read where the keychain refuses, and on the Mac,
    /// where it would ask for the login password after every update of an app that has no developer signature.
    private static func keep(_ tokens: Tokens) throws {
        let data = try JSONEncoder().encode(tokens)
        #if os(iOS)
        let value: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(item as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(item.merging(value) { $1 } as CFDictionary, nil) }
        if status == errSecSuccess { try? FileManager.default.removeItem(at: file); return }
        SecItemDelete(item as CFDictionary)
        #endif
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    static func forget() {
        #if os(iOS)
        SecItemDelete(item as CFDictionary)
        #endif
        try? FileManager.default.removeItem(at: file)
    }
}
