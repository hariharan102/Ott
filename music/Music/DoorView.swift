import SwiftUI
import WebKit

/// A Hairline line drawing that answers a finger. Its source is in music/Design.
struct Turntable: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.isAccessibilityElement = false
        if let url = Bundle.main.url(forResource: "turntable", withExtension: "html") { view.loadFileURL(url, allowingReadAccessTo: url) }
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// One page for both: signing in, and making an account.
struct DoorView: View {
    @Environment(Music.self) private var music
    @State private var email = ""
    @State private var password = ""
    @State private var new = false
    @State private var busy = false
    @FocusState private var focus: Field?
    private enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Turntable().frame(height: 256).accessibilityHidden(true)
                Text("All your music,\nwherever you are").font(.system(size: 32, weight: .bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 12) {
                    field(.email) { TextField("Email", text: $email).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.next) }
                    field(.password) { SecureField("Password", text: $password).textContentType(new ? .newPassword : .password).submitLabel(.go) }
                    if new { Text("At least 8 characters").font(.system(size: 13)).foregroundStyle(Theme.quiet).padding(.leading, 16) }
                }
                .onSubmit { if focus == .email { focus = .password } else { submit() } }
                VStack(spacing: 8) {
                    Button(action: submit) { Text(busy ? "One moment…" : new ? "Create Account" : "Sign In").frame(maxWidth: .infinity) }
                        .buttonStyle(PrimaryButtonStyle()).disabled(!ready)
                    Button(new ? "I already have an account" : "Create an account") { new.toggle() }
                        .font(.system(size: 17, weight: .medium)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 24).frame(maxWidth: 460).frame(maxWidth: .infinity)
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
            if new { await music.signUp(email: email, password: password) } else { await music.signIn(email: email, password: password) }
            password = ""
            busy = false
        }
    }
}
