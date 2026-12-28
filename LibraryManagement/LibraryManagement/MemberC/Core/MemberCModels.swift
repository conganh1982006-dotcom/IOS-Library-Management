import Foundation

nonisolated enum MCCopyStatus: String, CaseIterable {
    case available = "AVAILABLE", borrowed = "BORROWED", damaged = "DAMAGED"
    case underRepair = "UNDER_REPAIR", lost = "LOST", retired = "RETIRED"

    /// Trạng thái suy ra từ số issue còn mở; LOST / RETIRED giữ nguyên.
    func afterIssues(open: Int64, repairing: Int64) -> MCCopyStatus {
        if self == .lost || self == .retired { return self }
        if repairing > 0 { return .underRepair }
        return open > 0 ? .damaged : .available
    }
}
nonisolated enum CopyCondition: String, CaseIterable { case new = "NEW", good = "GOOD", fair = "FAIR", poor = "POOR" }
nonisolated enum LoanState: String { case active = "ACTIVE", returned = "RETURNED", lost = "LOST" }
nonisolated enum IssueState: String { case open = "OPEN", repairing = "REPAIRING", resolved = "RESOLVED" }
nonisolated enum FineKind: String { case overdue = "OVERDUE", damage = "DAMAGE", lostBook = "LOST_BOOK" }
nonisolated enum PaymentState: String { case pending = "PENDING", success = "SUCCESS", failed = "FAILED" }

nonisolated protocol DocumentModel: Identifiable {
    static var collection: String { get }
    init(id: String, fields: Fields) throws
}
private nonisolated func need<T>(_ value: T?, _ field: String) throws -> T {
    guard let value else { throw LibraryError.invalidValue("Field '\(field)'") }
    return value
}

nonisolated struct LibrarySettings: Equatable {
    var loanDays, renewalDays, tierDays, rateFirst, rateNext: Int64
    init(loanDays: Int64, renewalDays: Int64, tierDays: Int64, rateFirst: Int64, rateNext: Int64) {
        self.loanDays = loanDays; self.renewalDays = renewalDays; self.tierDays = tierDays
        self.rateFirst = rateFirst; self.rateNext = rateNext
    }
    init(fields f: Fields) throws {
        self.init(loanDays: try need(f.int("loanDays"), "loanDays"),
                  renewalDays: try need(f.int("renewalDays"), "renewalDays"),
                  tierDays: try need(f.int("tierDays"), "tierDays"),
                  rateFirst: try need(f.int("rateFirst"), "rateFirst"),
                  rateNext: try need(f.int("rateNext"), "rateNext"))
    }
    /// Số ngày 1…36.500, đơn giá 0…1 tỷ VND/ngày.
    var isValid: Bool {
        [loanDays, renewalDays, tierDays].allSatisfy { (1...36_500).contains($0) }
            && [rateFirst, rateNext].allSatisfy { (0...1_000_000_000).contains($0) }
    }
    var fields: Fields {
        ["loanDays": .int(loanDays), "renewalDays": .int(renewalDays), "tierDays": .int(tierDays),
         "rateFirst": .int(rateFirst), "rateNext": .int(rateNext)]
    }
}

/// `availableQuantity` chỉ đổi qua checkout / returnCopy (proposal §4.4). Nguồn thật là status của từng copy.
nonisolated final class MCBook: DocumentModel, LibraryRecord {
    static let collection = "books"
    let id: String
    let title: String
    let categoryId: String?
    let authorIds: [String]
    let isbn: String?
    let publisher: String?
    let publicationYear: Int64?
    let isActive: Bool
    private(set) var totalQuantity = 0
    private(set) var availableQuantity = 0

    init(id: String, fields f: Fields) throws {
        self.id = id
        title = try need(f.str("title"), "title")
        categoryId = f.str("categoryId")
        authorIds = f.strings("authorIds")
        isbn = f.str("isbn")
        publisher = f.str("publisher")
        publicationYear = f.int("publicationYear")
        isActive = f.bool("active") ?? false
    }
    func setStock(total: Int, available: Int) {
        totalQuantity = max(0, total)
        availableQuantity = min(max(0, available), totalQuantity)
    }
    func checkout(quantity: Int) throws {
        guard quantity > 0, quantity <= availableQuantity else { throw LibraryError.invalidValue("Quantity") }
        availableQuantity -= quantity
    }
    func returnCopy(quantity: Int) throws {
        guard quantity > 0, availableQuantity + quantity <= totalQuantity else { throw LibraryError.invalidValue("Quantity") }
        availableQuantity += quantity
    }
    func validate() -> Bool { !title.isEmpty && (0...totalQuantity).contains(availableQuantity) }
    func displaySummary() -> String { "\(title) · \(availableQuantity) available" }
}

nonisolated struct MCAuthor: DocumentModel {
    static let collection = "authors"
    let id, name: String
    let birthYear: Int64?
    let isActive: Bool
    init(id: String, fields f: Fields) throws {
        self.id = id; name = try need(f.str("name"), "name")
        birthYear = f.int("birthYear"); isActive = f.bool("active") ?? false
    }
}
nonisolated struct MCCategory: DocumentModel {
    static let collection = "categories"
    let id, name: String
    let isActive: Bool
    init(id: String, fields f: Fields) throws {
        self.id = id; name = try need(f.str("name"), "name"); isActive = f.bool("active") ?? false
    }
}
nonisolated struct MCBookCopy: DocumentModel {
    static let collection = "copies"
    let id, bookId: String
    let status: MCCopyStatus
    let condition: CopyCondition?
    let shelfLocation, barcode, activeLoanItemId: String?
    let openIssues, repairingIssues: Int64
    init(id: String, fields f: Fields) throws {
        self.id = id
        bookId = try need(f.str("bookId"), "bookId")
        status = try need(f.str("status").flatMap(MCCopyStatus.init), "status")
        condition = f.str("conditionGrade").flatMap(CopyCondition.init)
        shelfLocation = f.str("shelfLocation"); barcode = f.str("barcode")
        activeLoanItemId = f.str("activeLoanItemId")
        openIssues = f.int("openIssues") ?? 0; repairingIssues = f.int("repairingIssues") ?? 0
    }
}
nonisolated struct MCLoanTicket: DocumentModel {
    static let collection = "loanTickets"
    let id, borrowerId: String
    let policy: LibrarySettings
    init(id: String, fields f: Fields) throws {
        self.id = id; borrowerId = try need(f.str("borrowerId"), "borrowerId")
        policy = try LibrarySettings(fields: try need(f.map("policy"), "policy"))
    }
}
nonisolated struct MCLoanItem: DocumentModel {
    static let collection = "loanItems"
    let id, ticketId, copyId, bookId, borrowerId: String
    let state: LoanState
    let dueDay: Int64
    init(id: String, fields f: Fields) throws {
        self.id = id
        ticketId = try need(f.str("ticketId"), "ticketId")
        copyId = try need(f.str("copyId"), "copyId")
        bookId = try need(f.str("bookId"), "bookId")
        borrowerId = try need(f.str("borrowerId"), "borrowerId")
        state = try need(f.str("state").flatMap(LoanState.init), "state")
        dueDay = try need(f.int("dueDay"), "dueDay")
    }
}
nonisolated struct DamageReport: DocumentModel {
    static let collection = "damageReports"
    let id, copyId, batchId, reason: String
    let loanItemId, damageType, severity, resolution: String?
    let repairCost: Int64?
    let state: IssueState
    init(id: String, fields f: Fields) throws {
        self.id = id
        copyId = try need(f.str("copyId"), "copyId")
        batchId = try need(f.str("batchId"), "batchId")
        reason = try need(f.str("reason"), "reason")
        loanItemId = f.str("loanItemId"); damageType = f.str("damageType")
        severity = f.str("severity"); resolution = f.str("resolution")
        repairCost = f.int("repairCost")
        state = try need(f.str("state").flatMap(IssueState.init), "state")
    }
}
nonisolated struct MCFine: DocumentModel, LibraryRecord {
    static let collection = "fines"
    let id, borrowerId, loanItemId, reason: String
    let kind: FineKind
    let originalVnd, paidVnd, waivedVnd: Int64
    var outstandingVnd: Int64 { originalVnd - paidVnd - waivedVnd }
    init(id: String, fields f: Fields) throws {
        self.id = id
        borrowerId = try need(f.str("borrowerId"), "borrowerId")
        loanItemId = try need(f.str("loanItemId"), "loanItemId")
        reason = try need(f.str("reason"), "reason")
        kind = try need(f.str("kind").flatMap(FineKind.init), "kind")
        originalVnd = try need(f.int("originalVnd"), "originalVnd")
        paidVnd = f.int("paidVnd") ?? 0; waivedVnd = f.int("waivedVnd") ?? 0
    }
    func validate() -> Bool { originalVnd >= 0 && outstandingVnd >= 0 }
    func displaySummary() -> String { "\(kind.rawValue): \(outstandingVnd.vnd) due" }
}
nonisolated struct FinePayment: DocumentModel {
    static let collection = "finePayments"
    let id, fineId, borrowerId, initiatedBy: String
    let amountVnd: Int64
    let state: PaymentState
    init(id: String, fields f: Fields) throws {
        self.id = id
        fineId = try need(f.str("fineId"), "fineId")
        borrowerId = try need(f.str("borrowerId"), "borrowerId")
        initiatedBy = try need(f.str("initiatedBy"), "initiatedBy")
        amountVnd = try need(f.int("amountVnd"), "amountVnd")
        state = try need(f.str("state").flatMap(PaymentState.init), "state")
    }
}
