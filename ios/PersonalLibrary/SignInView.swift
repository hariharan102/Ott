import SwiftUI
import WebKit

/// A Hairline line drawing that answers a finger. The sources are in mac/Design.
private struct HairlineFigure: UIViewRepresentable {
    let name: String
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.isAccessibilityElement = false
        // Drawn for the Mac's grey. Here the ground is black.
        if let url = Bundle.main.url(forResource: name, withExtension: "html"), let page = try? String(contentsOf: url, encoding: .utf8) {
            view.loadHTMLString(page.replacingOccurrences(of: "#272727", with: "#000000").replacingOccurrences(of: "<meta charset=\"utf-8\">", with: "<meta charset=\"utf-8\"><meta name=viewport content=\"width=device-width\">"), baseURL: nil)
        }
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct SignInView: View {
    @Environment(Library.self) private var library
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @FocusState private var focus: Field?
    private enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HairlineFigure(name: "sleeves").frame(height: 260).accessibilityHidden(true)
                Text("Your films and photos, on your own shelf").font(.system(size: 32, weight: .bold)).accessibilityAddTraits(.isHeader)
                VStack(spacing: 12) {
                    field(.email) { TextField("Email", text: $email).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.next) }
                    field(.password) { SecureField("Password", text: $password).textContentType(.password).submitLabel(.go) }
                }
                .onSubmit { if focus == .email { focus = .password } else { submit() } }
                Button(action: submit) { Text(busy ? "Signing in…" : "Sign In").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(!ready)
            }
            .padding(24).frame(maxWidth: 460).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func field(_ field: Field, @ViewBuilder content: () -> some View) -> some View {
        content().focused($focus, equals: field).font(.system(size: 17)).padding(.horizontal, 16).frame(height: 52)
            .background(Theme.raised, in: .rect(cornerRadius: 14))
            .contentShape(.rect).onTapGesture { focus = field }
    }

    private var ready: Bool { !busy && !password.isEmpty && !email.trimmingCharacters(in: .whitespaces).isEmpty }

    private func submit() {
        guard ready else { return }
        busy = true
        Task {
            await library.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            password = ""
            busy = false
        }
    }
}

struct OfflineView: View {
    @Environment(Library.self) private var library
    var body: some View {
        VStack(spacing: 10) {
            Text("You're Offline").font(.system(size: 22, weight: .bold))
            Text("Check your internet connection, then try again.").foregroundStyle(.secondary)
            Button("Try Again") { Task { await library.connect() } }.buttonStyle(PrimaryButtonStyle()).padding(.top, 14)
        }
        .multilineTextAlignment(.center).padding(32)
    }
}
