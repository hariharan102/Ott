import Foundation
import Observation

/// Who is using the app and whether they are let in. The film and the music app both start from here.
@MainActor @Observable
class Membership {
    enum Phase {
        case opening, offline, signedOut, ready
        /// Signed in, but the owner has not let this account in, or no longer does.
        case waiting
    }

    @ObservationIgnored let account: any AccountService
    private(set) var phase = Phase.opening
    private(set) var email = ""
    /// Why the library could not be opened, when it is not simply the connection.
    private(set) var trouble: String?
    var message: String?

    init(account: any AccountService) { self.account = account }

    /// Fetches what the app shows. Throws when this person may not see it.
    func load() async throws {}
    /// Puts away what belonged to the person who left.
    func clear() async {}

    func connect() async {
        phase = .opening
        do {
            email = try await account.currentUser().email
            try await enter()
        } catch { fail(error) }
    }

    func signIn(email: String, password: String) async {
        await join { try await self.account.signIn(email: email, password: password) }
    }

    func signUp(email: String, password: String) async {
        await join {
            let user = try await self.account.signUp(email: email, password: password)
            if user == nil { self.message = "Open the link we sent to \(email), then sign in." }
            return user
        }
    }

    private func join(_ ask: () async throws -> LibraryUser?) async {
        do {
            guard let user = try await ask() else { return }
            email = user.email
        } catch { message = error is URLError ? "Check your internet connection, then try again." : error.localizedDescription; return }
        do { try await enter() } catch { fail(error) }
    }

    private func enter() async throws {
        try await load()
        trouble = nil
        phase = .ready
    }

    /// Something in the way is no reason to ask for the password again: only a sign-in that has really ended is.
    private func fail(_ error: Error) {
        trouble = nil
        switch error {
        case LibraryError.response(403, let reason): trouble = reason; phase = .waiting
        case let error as LibraryError where error.needsSignIn: phase = .signedOut
        case is URLError: phase = .offline
        default: trouble = error.localizedDescription; phase = .offline
        }
    }

    func signOut() async {
        try? await account.signOut()
        account.clearSession()
        await clear()
        email = ""
        phase = .signedOut
    }

    func refresh() async {
        guard phase == .ready else { return }
        do { try await load() }
        catch let error as LibraryError where error.isRefusal {
            // Access was taken away while the app was open.
            await clear()
            fail(error)
        } catch { await handle(error) }
    }

    func handle(_ error: Error) async {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        if (error as? LibraryError)?.needsSignIn == true {
            account.clearSession()
            await clear()
            email = ""
            phase = .signedOut
            message = "Your session ended. Sign in again."
        } else { message = error.localizedDescription }
    }
}
