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

/// One page for both: signing in, and making an account.
struct SignInView: View {
    @Environment(Library.self) private var library
    @State private var email = ""
    @State private var password = ""
    @State private var new = false
    @State private var busy = false
    @FocusState private var focus: Field?
    private enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HairlineFigure(name: "sleeves").frame(height: 260).accessibilityHidden(true)
                Text("Your films, on your own shelf").font(.system(size: 32, weight: .bold)).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 12) {
                    field(.email) { TextField("Email", text: $email).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.next) }
                    field(.password) { SecureField("Password", text: $password).textContentType(new ? .newPassword : .password).submitLabel(.go) }
                    if new { Text("At least 8 characters").font(.system(size: 13)).foregroundStyle(.secondary).padding(.leading, 16) }
                }
                .onSubmit { if focus == .email { focus = .password } else { submit() } }
                VStack(spacing: 8) {
                    Button(action: submit) { Text(busy ? "One moment…" : new ? "Create Account" : "Sign In").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(!ready)
                    Button(new ? "I already have an account" : "Create an account") { new.toggle() }
                        .font(.system(size: 17, weight: .medium)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44)
                }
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

    private var ready: Bool { !busy && password.count >= (new ? 8 : 1) && !email.trimmingCharacters(in: .whitespaces).isEmpty }

    private func submit() {
        guard ready else { return }
        busy = true
        Task {
            let email = email.trimmingCharacters(in: .whitespaces)
            if new { await library.signUp(email: email, password: password) } else { await library.signIn(email: email, password: password) }
            password = ""
            busy = false
        }
    }
}

struct OfflineView: View {
    @Environment(Library.self) private var library
    var body: some View {
        VStack(spacing: 10) {
            Text(library.trouble == nil ? "You're Offline" : "The Library Isn't Answering").font(.system(size: 22, weight: .bold))
            Text(library.trouble ?? "Check your internet connection, then try again.").foregroundStyle(.secondary)
            Button("Try Again") { Task { await library.connect() } }.buttonStyle(PrimaryButtonStyle()).padding(.top, 14)
        }
        .multilineTextAlignment(.center).padding(32)
    }
}

/// Signed in, but not let in by the owner.
struct WaitingView: View {
    @Environment(Library.self) private var library
    var body: some View {
        VStack(spacing: 10) {
            Text("Almost There").font(.system(size: 22, weight: .bold))
            Text(library.trouble ?? "").foregroundStyle(.secondary)
            Text(library.email).foregroundStyle(.secondary)
            Button("Check Again") { Task { await library.connect() } }.buttonStyle(PrimaryButtonStyle()).padding(.top, 14)
            Button("Sign Out") { Task { await library.signOut() } }.foregroundStyle(.white).frame(minHeight: 44)
        }
        .multilineTextAlignment(.center).padding(32)
    }
}
