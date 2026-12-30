import SwiftUI

@main
struct PersonalLibraryApp: App {
    @State private var library = Library()

    var body: some Scene {
        Window("Personal Library", id: "library") {
            RootView()
                .environment(library)
                .preferredColorScheme(.dark)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1470, height: 838)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Upload Films…") { library.chooseUploads() }
                    .keyboardShortcut("o")
                    .disabled(library.phase != .ready || !library.manages)
                Button("Refresh Library") { Task { await library.refresh() } }
                    .keyboardShortcut("r")
                    .disabled(library.phase != .ready)
            }
        }
    }
}

struct RootView: View {
    @Environment(Library.self) private var library

    var body: some View {
        @Bindable var library = library
        ZStack {
            Theme.canvas.ignoresSafeArea()
            switch library.phase {
            case .opening: ProgressView().controlSize(.small)
            case .offline: OfflineView()
            case .waiting: WaitingView()
            case .signedOut: SignInView()
            case .ready: LibraryShell()
            }
            if let file = library.open {
                Viewer(file: file).id(file.id).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: library.open)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .alert("Personal Library", isPresented: Binding(get: { library.message != nil }, set: { if !$0 { library.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(library.message ?? "") }
        .task {
            await library.connect()
            #if DEBUG
            // Lets a script open any screen for a screenshot, against the test backend only.
            let env = ProcessInfo.processInfo.environment
            if library.phase == .signedOut, let email = env["LIBRARY_TEST_EMAIL"], let password = env["LIBRARY_TEST_PASSWORD"] {
                await library.signIn(email: email, password: password)
            }
            if let paths = env["LIBRARY_TEST_STAGE"] { library.stage(paths.split(separator: "|").map { URL(filePath: String($0)) }) }
            if let name = env["LIBRARY_TEST_OPEN"] { library.open = library.files.first { $0.name == name } }
            #endif
        }
    }
}
