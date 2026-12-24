import Foundation

// Firestore stores the ID in the path. The service attaches it after decoding.
nonisolated protocol LMSRow: Decodable, Identifiable where ID == String {
    var documentID: String? { get set }
}
extension LMSRow {
    nonisolated var id: String { documentID ?? "" }
}
nonisolated struct Book: LMSRow {
    var documentID: String?
    let title, titleKey: String
    let categoryId: String?
    let authorIds: [String]
    let isbn, synopsis, coverUrl, publisher, languageCode, edition: String?
    let pageCount, publicationYear: Int64?
    let active: Bool
}
nonisolated struct Author: LMSRow {
    var documentID: String?
    let name: String
    let biography, nationality, portraitUrl: String?
    let birthYear: Int64?
    let active: Bool
}
nonisolated struct Category: LMSRow {
    var documentID: String?
    let name: String
    let active: Bool
}
nonisolated struct BookCopy: LMSRow {
    var documentID: String?
    let bookId, status: String
    let activeLoanItemId, conditionGrade, shelfLocation, barcode: String?
    let openIssues, repairingIssues: Int64
}
nonisolated struct BookDetail: Identifiable {
    let book: Book
    let authors: [Author]
    let category: Category?
    let copies: [BookCopy]
    var id: String { book.id }
    var authorNames: String { authors.map(\.name).joined(separator: ", ") }
    // Never use the historical availableCount field in the seed.
    var availableCount: Int { copies.count }
}
nonisolated struct Catalog {
    let entries: [BookDetail]
    let authors: [Author]
    let categories: [Category]
    init(books: [Book] = [], authors: [Author] = [], categories: [Category] = [], copies: [BookCopy] = []) {
        let grouped = Dictionary(grouping: copies.filter { $0.status == "AVAILABLE" }, by: \.bookId)
        let people = Dictionary(uniqueKeysWithValues: authors.map { ($0.id, $0) })
        let genres = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        self.authors = authors.filter(\.active).sorted { $0.name < $1.name }
        self.categories = categories.filter(\.active).sorted { $0.name < $1.name }
        entries = books.filter(\.active).sorted { $0.titleKey < $1.titleKey }.map { book in
            BookDetail(
                book: book, authors: book.authorIds.compactMap { people[$0] },
                category: book.categoryId.flatMap { genres[$0] },
                copies: (grouped[book.id] ?? []).sorted { $0.id < $1.id })
        }
    }
    func detail(_ id: String) -> BookDetail? { entries.first { $0.id == id } }
    func search(
        _ text: String, author: String? = nil, category: String? = nil,
        availableOnly: Bool = false
    ) -> [BookDetail] {
        func normalized(_ s: String) -> String {
            s.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
                .replacingOccurrences(of: "đ", with: "d")
        }
        let terms = normalized(text).split(whereSeparator: { $0.isWhitespace }).map { String($0) }
        return entries.filter { entry in
            if let author, !entry.book.authorIds.contains(author) { return false }
            if let category, entry.book.categoryId != category { return false }
            if availableOnly && entry.availableCount == 0 { return false }
            let fields = [
                entry.id, entry.book.title, entry.authorNames, entry.category?.name ?? "",
                entry.book.isbn ?? "",
            ]
            let index = normalized(fields.joined(separator: " "))
            return terms.allSatisfy { index.contains($0) }
        }
    }
}
nonisolated enum LoanProblem: String, LocalizedError {
    case session = "Phiên đăng nhập đã thay đổi hoặc bị vô hiệu hóa."
    case forbidden = "Bạn không có quyền thực hiện thao tác này."
    case invalid = "Kiểm tra ID, số lượng và lý do đã nhập."
    case cart = "Cần 1–2 cuốn. Không được quét trùng Copy ID."
    case stock = "Đầu sách hoặc bản sao không còn hợp lệ. Kiểm tra thứ tự và tồn kho."
    case stale = "Trạng thái đã thay đổi hoặc mã lệnh đã dùng. Hãy tải lại."
    case overdue = "Không được gia hạn khi đã quá hạn."
    case separate = "Chỉ trả gộp hai cuốn lành, đúng hạn của cùng độc giả."
    case data = "Thiếu dữ liệu hoặc sai cấu trúc."
    var errorDescription: String? { rawValue }
}
nonisolated struct BorrowCart {
    private(set) var bookIDs: [String] = []
    func quantity(_ id: String) -> Int { bookIDs.filter { $0 == id }.count }
    mutating func add(_ row: BookDetail) throws {
        guard bookIDs.count < 2 else { throw LoanProblem.cart }
        guard row.book.active, quantity(row.id) < row.availableCount else { throw LoanProblem.stock }
        bookIDs.append(row.id)
    }
    mutating func remove(_ id: String) {
        if let index = bookIDs.lastIndex(of: id) { bookIDs.remove(at: index) }
    }
    mutating func clear() { bookIDs.removeAll() }
}
nonisolated struct LibraryAccount: Decodable {
    let role: String
    let active: Bool
    let borrowerId: String?
    var staff: Bool { active && ["STAFF", "ADMIN"].contains(role) }
    func authorize(_ borrower: String) throws {
        guard staff || (active && role == "BORROWER" && borrowerId == borrower) else {
            throw LoanProblem.forbidden
        }
    }
}
nonisolated struct BorrowRequest: LMSRow {
    var documentID: String?
    let borrowerId, status, createdBy, lastOp: String
    let bookIds: [String]
    let handledBy, rejectionReason, ticketId: String?
    let createdAt: Date
    let handledAt: Date?
}
nonisolated struct LoanPolicy: Decodable {
    let loanDays, renewalDays, tierDays, rateFirst, rateNext: Int64
    func fee(due: Int64, on day: Int64) -> Int64 {
        let late = max(0, day - due)
        return min(late, tierDays) * rateFirst + max(0, late - tierDays) * rateNext
    }
}
nonisolated struct LoanTicket: LMSRow {
    var documentID: String?
    let issuedDay: Int64
    let borrowerId, issuedBy: String
    let requestId: String?
    let policy: LoanPolicy
    let copyIds, bookIds: [String]
}
nonisolated struct LoanItem: LMSRow {
    var documentID: String?
    let ticketId, borrowerId, copyId, bookId, state, lastOp: String
    let slot: Int
    let originalDueDay, dueDay, renewals: Int64
    let closedDay: Int64?
    let closedBy, closeMode: String?
}
nonisolated struct LoanFine: Decodable {
    let originalVnd, paidVnd, waivedVnd: Int64
    var balance: Int64 { max(0, originalVnd - paidVnd - waivedVnd) }
}
nonisolated enum LibraryDay {
    static func number(_ date: Date = Date()) -> Int64 {
        Int64(floor((date.timeIntervalSince1970 + 25200) / 86400))
    }
    static func label(_ day: Int64) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.timeZone = TimeZone(secondsFromGMT: 25200)
        f.dateFormat = "dd/MM/yyyy"
        return f.string(from: Date(timeIntervalSince1970: Double(day) * 86400))
    }
}
nonisolated struct LoanHistory {
    let items: [LoanItem]
    let tickets: [String: LoanTicket]
    let outstandingVnd: Int64
    let today: Int64
    var active: [LoanItem] { items.filter { $0.state == "ACTIVE" }.sorted { $0.dueDay < $1.dueDay } }
    var closed: [LoanItem] { items.filter { $0.state != "ACTIVE" } }
    var overdueCount: Int { active.filter { $0.dueDay < today }.count }
    var estimatedOverdueVnd: Int64 {
        active.reduce(0) { sum, item in
            sum + (tickets[item.ticketId]?.policy.fee(due: item.dueDay, on: today) ?? 0)
        }
    }
}
