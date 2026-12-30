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
        Doorway(figure: .sleeves) {
            Text("Your films, on your own shelf")
                .font(.system(size: 32, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                field(.email) { TextField("Email", text: $email).textContentType(.username) }
                field(.password) { SecureField(new ? "Password, at least 8 characters" : "Password", text: $password).textContentType(new ? .newPassword : .password) }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .onSubmit(submit)
            VStack(spacing: 12) {
                Button(action: submit) { Text(busy ? "One moment…" : new ? "Create account" : "Sign in").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!ready)
                Button(new ? "I already have an account" : "Create an account") { new.toggle() }
                    .buttonStyle(.plain).font(.system(size: 14, weight: .medium)).frame(maxWidth: .infinity, minHeight: 28).contentShape(.rect)
            }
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
        Doorway(figure: .sleeves) {
            VStack(alignment: .leading, spacing: 12) {
                Text(library.trouble == nil ? "You're offline" : "The library isn't answering").font(.system(size: 28, weight: .medium))
                Text(library.trouble ?? "Check your internet connection, then try again.").foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Button("Try again") { Task { await library.connect() } }.buttonStyle(PrimaryButtonStyle())
        }
    }
}

/// Signed in, but not let in by the owner.
struct WaitingView: View {
    @Environment(Library.self) private var library
    var body: some View {
        Doorway(figure: .sleeves) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Almost there").font(.system(size: 28, weight: .medium))
                Text(library.trouble ?? "").foregroundStyle(.secondary)
                Text(library.email).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                Button("Check again") { Task { await library.connect() } }.buttonStyle(PrimaryButtonStyle())
                Button("Sign out") { Task { await library.signOut() } }.buttonStyle(.plain)
            }
        }
    }
}
