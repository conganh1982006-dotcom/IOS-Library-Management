import Foundation

nonisolated protocol AuthProvider {
    func signIn(email: String, password: String) async throws -> String   // trả UID
    func register(email: String, password: String) async throws -> String
    func signOut() throws
}

/// Auth giả cho demo / test.
nonisolated final class MemoryAuth: AuthProvider {
    private var accounts: [String: (uid: String, password: String)] = [:]
    func add(email: String, password: String, uid: String) { accounts[email.lowercased()] = (uid, password) }
    func signIn(email: String, password: String) async throws -> String {
        guard let a = accounts[email.lowercased()], a.password == password else {
            throw LibraryError.invalidValue("Email or password")
        }
        return a.uid
    }
    func register(email: String, password: String) async throws -> String {
        guard accounts[email.lowercased()] == nil else { throw LibraryError.alreadyExists("Account") }
        guard password.count >= 6 else { throw LibraryError.invalidValue("Password (min 6 characters)") }
        let uid = Validators.newID()
        add(email: email, password: password, uid: uid)
        return uid
    }
    func signOut() throws {}
}

nonisolated final class AuthService {
    private let core: LibraryCore
    private let provider: AuthProvider
    init(core: LibraryCore, provider: AuthProvider) { self.core = core; self.provider = provider }

    /// Role luôn đọc từ users/{uid} trên server, không nhận từ giao diện.
    func signIn(email: String, password: String) async throws -> LibraryUser {
        try signOut()
        let uid = try await provider.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
        do {
            guard let fields = try await core.store.get("users", uid) else { throw LibraryError.profileMissing }
            let user = try LibraryUser.make(id: uid, fields: fields)
            guard user.isActive else { throw LibraryError.inactiveAccount }
            if user.role == .borrower && user.borrowerId == nil { throw LibraryError.profileMissing }
            core.user = user
            return user
        } catch {
            try? provider.signOut()
            throw error
        }
    }
    func signOut() throws {
        core.user = nil
        try provider.signOut()
    }
    /// Chỉ tạo tài khoản Auth. Profile + borrowerId phải do quản trị cấp (Rules cấm tự cấp role).
    func registerReader(email: String, password: String) async throws -> String {
        try signOut()      // Firebase tự đăng nhập tài khoản mới → kết thúc phiên cũ trước
        let uid = try await provider.register(email: email, password: password)
        try provider.signOut()
        return uid
    }
    /// Trường duy nhất người dùng được tự sửa trên users/{uid}.
    func updatePreferences(language: String, darkMode: Bool) async throws {
        let uid = try core.signedIn().id
        try await core.store.transaction { tx in
            try tx.update("users", uid, ["preferences": .map(["language": .string(language), "darkMode": .bool(darkMode)])])
        }
    }
}
