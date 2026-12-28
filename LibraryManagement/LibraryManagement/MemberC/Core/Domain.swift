import Foundation

// MARK: - Abstraction (proposal §4.1)
nonisolated protocol LibraryRecord {
    func validate() -> Bool
    func displaySummary() -> String
}
nonisolated protocol FeeCalculable {
    func calculateFee() -> Double
}

// MARK: - Inheritance: MCPerson → LibraryUser → Admin / Librarian / Reader, MCPerson → Borrower
nonisolated class MCPerson: Identifiable {
    let id: String
    private(set) var name: String
    init(id: String, name: String) { self.id = id; self.name = name }
}

nonisolated enum Role: String, CaseIterable { case borrower = "BORROWER", staff = "STAFF", admin = "ADMIN" }
nonisolated enum Permission { case manageCatalog, managePolicy, handleCirculation, initiatePayment }

/// Mật khẩu do Firebase Auth quản lý, app không lưu (encapsulation).
nonisolated class LibraryUser: MCPerson {
    let borrowerId: String?
    let isActive: Bool
    init(id: String, name: String, borrowerId: String?, isActive: Bool) {
        self.borrowerId = borrowerId
        self.isActive = isActive
        super.init(id: id, name: name)
    }
    // MARK: Polymorphism (lớp con override)
    var role: Role { .borrower }
    func canEditCatalog() -> Bool { false }
    func canManageTransactions() -> Bool { false }

    final func can(_ p: Permission) -> Bool {
        switch p {
        case .manageCatalog, .managePolicy: return canEditCatalog()
        case .handleCirculation: return canManageTransactions()
        case .initiatePayment: return true
        }
    }

    static func make(id: String, fields: Fields) throws -> LibraryUser {
        guard let role = fields.str("role").flatMap(Role.init) else { throw LibraryError.invalidValue("Role") }
        let type: LibraryUser.Type
        switch role {
        case .admin: type = Admin.self
        case .staff: type = Librarian.self
        case .borrower: type = Reader.self
        }
        return type.init(fields: fields, id: id)
    }
    required convenience init(fields: Fields, id: String) {
        self.init(id: id, name: fields.str("displayName") ?? id,
                  borrowerId: fields.str("borrowerId"), isActive: fields.bool("active") ?? false)
    }
}

nonisolated final class Admin: LibraryUser {
    override var role: Role { .admin }
    override func canEditCatalog() -> Bool { true }
    override func canManageTransactions() -> Bool { true }
}
/// Theo Security_Rules_Design.md: Librarian KHÔNG được sửa danh mục (proposal ghi là được — xem README).
nonisolated final class Librarian: LibraryUser {
    override var role: Role { .staff }
    override func canManageTransactions() -> Bool { true }
}
nonisolated final class Reader: LibraryUser {
    override var role: Role { .borrower }
}

nonisolated final class Borrower: MCPerson {
    private(set) var phone: String?
    private(set) var isActive: Bool
    private(set) var linkedUserId: String?
    init(id: String, fields: Fields) {
        phone = fields.str("phone")
        isActive = fields.bool("active") ?? false
        linkedUserId = fields.str("uid")
        super.init(id: id, name: fields.str("displayName") ?? id)
    }
}

// MARK: - Polymorphism qua protocol: mỗi loại phí tự tính theo cách riêng
nonisolated struct OverdueCharge: FeeCalculable {
    let dueDay: Int64
    let today: Int64
    let policy: LibrarySettings
    var lateDays: Int64 { FineCalculator.lateDays(dueDay: dueDay, on: today) }
    var amountVnd: Int64 { FineCalculator.overdueFee(dueDay: dueDay, on: today, policy: policy) }
    func calculateFee() -> Double { Double(amountVnd) }
}
/// Phí đền hỏng/mất do nhân viên định giá (không tự suy ra từ chi phí sửa).
nonisolated struct CompensationCharge: FeeCalculable {
    let assessedVnd: Int64
    func calculateFee() -> Double { Double(assessedVnd) }
}
