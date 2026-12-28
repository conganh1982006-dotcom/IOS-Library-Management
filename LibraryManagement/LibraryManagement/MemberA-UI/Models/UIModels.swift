import Foundation

// Model CHỈ dành cho giao diện. Tên khác với model của Member B (Book, BookCopy,
// BorrowRequest) để hai phần nằm chung một project mà không đụng nhau.

enum AppRole: String {
    case borrower = "BORROWER"      // rawValue trùng field role trong Firestore
    case staff = "STAFF"
    case admin = "ADMIN"

    var label: String {
        switch self {
        case .borrower: t("Borrower", "Người mượn")
        case .staff: t("Staff", "Nhân viên")
        case .admin: t("Admin", "Quản trị")
        }
    }
}

struct Person: Identifiable, Hashable {
    let id: String                  // mã thư viện, ví dụ B1024
    let name: String
    let email: String               // trống khi nhân viên không được đọc email của người mượn
    let role: AppRole
    var accountID = ""              // UID của Firebase Auth, trống khi chạy dữ liệu mẫu
}

enum BookCategory {
    /// Thể loại lưu bằng tiếng Anh, chỉ dịch lúc hiện lên màn hình.
    static func label(_ category: String) -> String {
        switch category {
        case "Computing": t("Computing", "Máy tính")
        case "Space": t("Space", "Vũ trụ")
        case "Physics": t("Physics", "Vật lý")
        case "Maths": t("Maths", "Toán")
        case "Theoretical Physics": t("Theoretical Physics", "Vật lý lý thuyết")
        case "Applied Mathematics": t("Applied Mathematics", "Toán ứng dụng")
        case "Computer Science": t("Computer Science", "Khoa học máy tính")
        case "Astrophysics": t("Astrophysics", "Vật lý thiên văn")
        default: category
        }
    }
}

struct LibraryBook: Identifiable, Hashable {
    let id: String
    var title: String
    var author: String
    var category: String
    let code: String
    var summary: String
    var summaryVi = ""
    let tint: UInt32                // màu nền trang chi tiết
    var cover: BookCover
    var isHidden = false            // sách chỉ ẩn đi, không xóa

    var shownSummary: String { t(summary, summaryVi.isEmpty ? summary : summaryVi) }
}

enum BookCover: Hashable {
    case picture(String)                          // ảnh cover-... và spine-... trong Assets
    case printed(cloth: ClothColor, emblem: Emblem)     // bìa vẽ bằng code cho sách mới
}

enum ClothColor: String, CaseIterable, Identifiable {
    case blue, brick, green, plum
    var id: String { rawValue }

    /// Màu sáng, màu tối và màu nền trang chi tiết.
    var shades: (light: UInt32, dark: UInt32, tint: UInt32) {
        switch self {
        case .blue: (0x2F6FA3, 0x12304F, 0xB9D5EA)
        case .brick: (0xCB5B3C, 0x7C2A1E, 0xF6C4AC)
        case .green: (0x3C7F63, 0x173F32, 0xBFE0CF)
        case .plum: (0x7B4B94, 0x361D49, 0xDCC8E8)
        }
    }

    var label: String {
        switch self {
        case .blue: t("Blue", "Xanh dương")
        case .brick: t("Brick red", "Đỏ gạch")
        case .green: t("Green", "Xanh lá")
        case .plum: t("Plum", "Tím mận")
        }
    }
}

enum Emblem: String, CaseIterable, Identifiable {
    case moon, leaf, peak, wave, star, sun
    var id: String { rawValue }

    var symbol: String {            // tên SF Symbol
        switch self {
        case .moon: "moon"
        case .leaf: "leaf"
        case .peak: "mountain.2"
        case .wave: "water.waves"
        case .star: "star"
        case .sun: "sun.max"
        }
    }
}

enum CopyStatus: String, CaseIterable, Identifiable {
    case available = "AVAILABLE"
    case borrowed = "BORROWED"
    case damaged = "DAMAGED"
    case underRepair = "UNDER_REPAIR"
    case lost = "LOST"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .available: t("Available", "Có sẵn")
        case .borrowed: t("Borrowed", "Đang mượn")
        case .damaged: t("Damaged", "Hỏng")
        case .underRepair: t("Under repair", "Đang sửa")
        case .lost: t("Lost", "Đã mất")
        }
    }

    var tone: Tone {
        switch self {
        case .available: .ok
        case .borrowed, .underRepair: .warn
        case .damaged, .lost: .bad
        }
    }
}

struct LibraryCopy: Identifiable, Hashable {
    let id: String                  // Copy ID, ví dụ COM0001-003
    let bookID: String
    var status: CopyStatus = .available
}

struct Loan: Identifiable, Hashable {
    let id: String
    let personID: String
    let bookID: String
    let copyID: String
    var dueDate: Date
    var terms = LibraryRules()      // luật lúc giao sách, đổi luật sau này không ảnh hưởng

    var daysLeft: Int { dueDate.daysFromToday }
    var isLate: Bool { daysLeft < 0 }

    var dueLabel: String {
        let days = daysLeft
        if days == 0 { return t("Due today", "Hẹn trả hôm nay") }
        if days < 0 { return t("\(-days) \(-days == 1 ? "day" : "days") late", "Trễ \(-days) ngày") }
        return t("\(days) \(days == 1 ? "day" : "days") left", "Còn \(days) ngày")
    }
}

struct LibraryRequest: Identifiable, Hashable {
    var id = UUID().uuidString
    let personID: String
    let bookIDs: [String]
    let askedOn: Date
    var approvedOn: Date?           // có ngày duyệt = đang chờ giao sách

    var isApproved: Bool { approvedOn != nil }
}

/// Phí trễ đã chốt lúc trả sách.
struct Fine: Identifiable, Hashable {
    var id = UUID().uuidString
    let personID: String
    let bookID: String
    let amount: Int
    var paid = 0
    var waived = 0
    let daysLate: Int
    let closedOn: Date

    var remaining: Int { amount - paid - waived }
}

/// Khoản trả tiền đang chờ. Nợ CHỈ giảm khi một nhân viên khác xác nhận.
struct Payment: Identifiable, Hashable {
    var id = UUID().uuidString
    let fineID: String
    let personID: String
    let amount: Int
    let startedBy: String
}

struct PastLoan: Identifiable, Hashable {
    enum Ending { case returned, damaged, lost }
    var id = UUID().uuidString
    let personID: String
    let bookID: String
    let ending: Ending
    let closedOn: Date

    var label: String {
        let day = closedOn.dayLabel
        return switch ending {
        case .returned: t("Returned \(day)", "Trả ngày \(day)")
        case .damaged: t("Returned damaged \(day)", "Trả ngày \(day), bị hỏng")
        case .lost: t("Lost \(day)", "Báo mất ngày \(day)")
        }
    }
}

struct LibraryMail: Identifiable, Hashable {
    var id = UUID().uuidString
    let personID: String
    let text: String
}

/// Luật mượn sách. Admin đổi được trong Settings.
struct LibraryRules: Hashable {
    var loanDays = 14
    var renewalDays = 7
    var firstStepDays = 10          // số ngày trễ tính theo mức đầu
    var firstStepFee = 1_000
    var laterFee = 2_000
    static let maxBooks = 2         // mỗi người giữ tối đa 2 cuốn

    func fee(daysLate: Int) -> Int {
        guard daysLate > 0 else { return 0 }
        let first = min(daysLate, firstStepDays)
        return first * firstStepFee + (daysLate - first) * laterFee
    }
}

/// Sắc thái của chữ trạng thái.
enum Tone { case ok, warn, bad }

extension Date {
    static func inDays(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
    }

    /// 0 = hôm nay, số âm = đã qua.
    var daysFromToday: Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: .now),
                                       to: calendar.startOfDay(for: self)).day ?? 0
    }

    /// "24 Dec" hoặc "24/12"
    var dayLabel: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Look.shared.language == .vietnamese ? "vi_VN" : "en_GB")
        formatter.dateFormat = Look.shared.language == .vietnamese ? "dd/MM" : "d MMM"
        return formatter.string(from: self)
    }
}

extension Int {
    /// 6000 -> "6.000 ₫"
    var vnd: String {
        formatted(.number.locale(Locale(identifier: "vi_VN"))) + "\u{00A0}₫"
    }
}
