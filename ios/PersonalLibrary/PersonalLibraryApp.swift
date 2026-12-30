import SwiftUI

@main
struct PersonalLibraryApp: App {
    @UIApplicationDelegateAdaptor(Turning.self) private var turning
    @State private var library = Library()
    @State private var desk = Desk()

    var body: some Scene {
        WindowGroup {
            RootView().environment(library).environment(desk).preferredColorScheme(.dark)
        }
    }
}

/// The library stands upright. Films lie down.
final class Turning: NSObject, UIApplicationDelegate {
    private static var allowed: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : Self.allowed
    }

    @MainActor static func turn(_ wanted: UIInterfaceOrientationMask, allowing mask: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        allowed = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach { window in
                var top = window.rootViewController
                while let current = top { current.setNeedsUpdateOfSupportedInterfaceOrientations(); top = current.presentedViewController }
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: wanted))
        }
    }
}

struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scene

    var body: some View {
        @Bindable var library = library
        ZStack {
            Theme.canvas.ignoresSafeArea()
            switch library.phase {
            case .opening: ProgressView()
            case .offline: OfflineView()
            case .waiting: WaitingView()
            case .signedOut: SignInView()
            case .ready: LibraryShell()
            }
        }
        .fullScreenCover(item: $library.open) { file in Viewer(file: file).messages(library).preferredColorScheme(.dark) }
        .messages(library, unless: library.open != nil)
        .onChange(of: scene) { _, new in
            guard new == .active else { return }
            Task { if library.phase == .offline || library.phase == .waiting { await library.connect() } else { await library.refresh() } }
        }
        .task {
            Desk.clearLeftovers()
            await library.connect()
            #if DEBUG
            // Lets a script open any screen for a screenshot, against the test backend only.
            let env = ProcessInfo.processInfo.environment
            if library.phase == .signedOut, let email = env["LIBRARY_TEST_EMAIL"], let password = env["LIBRARY_TEST_PASSWORD"] {
                await library.signIn(email: email, password: password)
            }
            if let name = env["LIBRARY_TEST_WATCHED"], let file = library.files.first(where: { $0.name == name }) { library.record(file, seconds: 30, duration: 62) }
            if let paths = env["LIBRARY_TEST_STAGE"] { library.stage(paths.split(separator: "|").map { URL(filePath: String($0)) }) }
            if env["LIBRARY_TEST_SEND"] != nil { library.uploadStaged() }
            if let name = env["LIBRARY_TEST_OPEN"] { library.open = library.files.first { $0.name == name } }
            #endif
        }
    }
}

extension View {
    /// Says what went wrong. A film covers the library, so each shows its own.
    func messages(_ library: Library, unless covered: Bool = false) -> some View {
        alert("Personal Library", isPresented: Binding(get: { library.message != nil && !covered }, set: { if !$0 { library.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(library.message ?? "") }
    }
}
