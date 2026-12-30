import SwiftUI

/// The figure on one side, one short column on the other.
private struct Doorway<Content: View>: View {
    let figure: HairlineFigure.Name
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: 24) {
            HairlineFigure(name: figure).frame(maxWidth: 620, maxHeight: 500)
            VStack(alignment: .leading, spacing: 24) { content }.frame(width: 320)
        }
        .padding(40)
        .frame(maxWidth: 1040, maxHeight: .infinity)
    }
}

struct SignInView: View {
    @Environment(Library.self) private var library
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @FocusState private var focus: Field?
    private enum Field { case email, password }

    var body: some View {
        Doorway(figure: .sleeves) {
            Text("Your films and photos, on your own shelf")
                .font(.system(size: 32, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 12) {
                field(.email) { TextField("Email", text: $email).textContentType(.username) }
                field(.password) { SecureField("Password", text: $password).textContentType(.password) }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .onSubmit(submit)
            Button(action: submit) {
                Text(busy ? "Signing in…" : "Sign in").frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!ready)
        }
        .onAppear { focus = .email }
    }

    private func field(_ field: Field, @ViewBuilder content: () -> some View) -> some View {
        content()
            .focused($focus, equals: field)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Theme.raised, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(focus == field ? .white.opacity(0.5) : Theme.hairline) }
            .contentShape(.rect)
            .onTapGesture { focus = field }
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
        Doorway(figure: .sleeves) {
            VStack(alignment: .leading, spacing: 12) {
                Text("The library server isn't answering").font(.system(size: 28, weight: .medium))
                Text("Start it in Terminal from the project folder, then try again.").foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Text("PORT=8789 npm start")
                .font(.system(size: 13, design: .monospaced))
                .textSelection(.enabled)
                .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .background(Theme.raised, in: .rect(cornerRadius: 10))
            Button("Try again") { Task { await library.connect() } }.buttonStyle(PrimaryButtonStyle())
        }
    }
}
