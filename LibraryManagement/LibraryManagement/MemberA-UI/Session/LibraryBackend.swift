import Foundation

/// Cầu nối giữa UI và server. Bản mẫu không dùng, bản ghép có FirebaseBackend.
protocol LibraryBackend: AnyObject {
    func signIn(email: String, password: String, newBorrowerName: String?) async throws -> Person
    func requestVerification(email: String, password: String, createNew: Bool) async throws
    func signOut()
    /// Đọc mọi thứ người này được phép xem.
    func load(for person: Person) async throws -> LibrarySnapshot
    /// Chuẩn bị một lệnh ghi. Gọi lại lệnh này nhiều lần cũng chỉ ghi một lần.
    func job(for change: LibraryChange, by person: Person) -> LibraryJob
    /// Lệnh quản lý dùng lại mã thao tác khi thử lại.
    func memberJob(_ command: MemberCCommand, op: String, by person: Person) -> LibraryJob
    func canRetry(_ error: any Error) -> Bool
    func markRead(_ mail: LibraryMail)
}

typealias LibraryJob = () async throws -> Void

/// Những thay đổi server của nhóm đã nhận.
enum LibraryChange {
    case submit(bookIDs: [String])
    case cancel(LibraryRequest)
    case approve(LibraryRequest)
    case reject(LibraryRequest, reason: String)
    case handOver(LibraryRequest, copyIDs: [String])
    case renew(Loan)
    case close(Loan, PastLoan.Ending, reason: String?)
}

/// Toàn bộ dữ liệu của một lần tải.
struct LibrarySnapshot {
    var people: [Person] = []
    var books: [LibraryBook] = []
    var authors: [Author] = []
    var categories: [Category] = []
    var copies: [LibraryCopy] = []
    var loans: [Loan] = []
    var requests: [LibraryRequest] = []
    var fines: [Fine] = []
    var payments: [Payment] = []
    var past: [PastLoan] = []
    var mails: [LibraryMail] = []
    var reports: [DamageReport] = []
    var rules = LibraryRules()
}

enum SignInProblem: Error {
    case unknownEmail, wrongPassword, wrongEmailOrPassword, noConnection
    case setupRequired, verifyEmail
    case server(String)

    var text: String {
        switch self {
        case .unknownEmail: t("No account uses this email.", "Email này chưa có tài khoản.")
        case .wrongPassword: t("That password is not right.", "Mật khẩu chưa đúng.")
        case .wrongEmailOrPassword: t("Email or password is not right.", "Email hoặc mật khẩu chưa đúng.")
        case .noConnection: t("No connection. Try again.", "Mất kết nối. Thử lại nhé.")
        case .setupRequired:
            t("Enter your name to finish setting up your reader card.",
              "Nhập họ tên để hoàn tất thẻ bạn đọc.")
        case .verifyEmail:
            t("Verify your email first. If needed, resend the link below.",
              "Hãy xác minh email trước. Bạn có thể gửi lại liên kết bên dưới.")
        case .server(let message): message
        }
    }
}

struct LibraryRetry {
    let perform: () -> Void
}

struct SyncProblem: Identifiable {
    let id = UUID()
    let message: String
    var retry: LibraryRetry?
}
