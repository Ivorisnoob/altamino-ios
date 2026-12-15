import AltAminoCore
import SwiftUI

struct LoginView: View {
    @Environment(AminoSession.self) private var session
    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var error: String?
    @FocusState private var focus: Field?

    enum Field { case email, password }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#24135F"), Color(hex: "#0E0B1F"), Theme.background],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: Theme.purple.opacity(0.6), radius: 24)
                VStack(spacing: 6) {
                    Text("AltAmino").font(.system(size: 34, weight: .heavy))
                    Text("Sign in with your AltAmino account").font(.subheadline).foregroundStyle(Theme.secondaryText)
                }

                VStack(spacing: 12) {
                    TextField("Email", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .fieldStyle()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { Task { await signIn() } }
                        .fieldStyle()
                }

                if let error {
                    Text(error)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.unreadRed)
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }

                Button {
                    Task { await signIn() }
                } label: {
                    ZStack {
                        Text("Sign In").font(.headline.weight(.bold)).opacity(isWorking ? 0 : 1)
                        if isWorking { ProgressView().tint(.white) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.purple, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isWorking || email.isEmpty || password.isEmpty)
                .opacity(email.isEmpty || password.isEmpty ? 0.5 : 1)

                Spacer()
                Spacer()
            }
            .padding(.horizontal, 28)
        }
        .sensoryFeedback(.error, trigger: error)
    }

    private func signIn() async {
        guard !email.isEmpty, !password.isEmpty, !isWorking else { return }
        isWorking = true
        withAnimation { error = nil }
        defer { isWorking = false }
        do {
            try await session.signIn(email: email, password: password)
        } catch {
            withAnimation { self.error = (error as? AminoError)?.message ?? error.localizedDescription }
        }
    }
}

private extension View {
    func fieldStyle() -> some View {
        padding(.horizontal, 16)
            .frame(height: 52)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.1)))
    }
}
