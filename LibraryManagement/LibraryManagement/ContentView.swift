import SwiftUI
import FirebaseAuth

// Demo entry point. The team can replace it with its own session screen.
struct ContentView: View {
    @State private var uid: String?
    @State private var email = ""
    @State private var password = ""
    @State private var errorText = ""
    @State private var signingIn = false

    var body: some View {
        if let uid {
            MemberBView(uid: uid) {
                do {
                    try Auth.auth().signOut()
                    self.uid = nil
                    email = ""
                    errorText = ""
                } catch { errorText = error.localizedDescription }
            }
            .id(uid)
            .alert("Không thể đăng xuất", isPresented: Binding(
                get: { !errorText.isEmpty }, set: { if !$0 { errorText = "" } }
            )) { Button("Đóng") {} } message: { Text(errorText) }
        } else {
            NavigationStack {
                Form {
                    Section("Tài khoản thư viện") {
                        TextField("Email", text: $email).keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Mật khẩu", text: $password)
                        Button("Đăng nhập") { Task { await login() } }
                            .disabled(email.isEmpty || password.isEmpty || signingIn)
                        if signingIn { ProgressView() }
                        if !errorText.isEmpty { Text(errorText).foregroundStyle(.red) }
                    }
                }.navigationTitle("Library Management")
            }
        }
    }

    @MainActor private func login() async {
        guard !signingIn else { return }
        signingIn = true
        errorText = ""
        defer {
            password = ""
            signingIn = false
        }
        do {
            let result = try await Auth.auth().signIn(
                withEmail:email.trimmingCharacters(in:.whitespacesAndNewlines),password:password)
            uid = result.user.uid
        } catch { errorText = error.localizedDescription }
    }
}
