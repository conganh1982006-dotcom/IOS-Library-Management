import Foundation

nonisolated enum AuditAction: String {
    case book = "BOOK", author = "AUTHOR", category = "CATEGORY", copy = "COPY", retire = "RETIRE"
    case borrower = "BORROWER", damage = "DAMAGE", startRepair = "START_REPAIR", resolve = "RESOLVE"
    case returnBook = "RETURN", returnDamaged = "RETURN_DAMAGED", lost = "LOST"
    case assess = "ASSESS", waive = "WAIVE", payStart = "PAY_START", confirm = "CONFIRM", policy = "POLICY"
}

/// Biên nhận auditLogs/{op}: vừa là nhật ký, vừa chống ghi trùng khi bấm lại / mất mạng.
nonisolated struct Receipt {
    let op: String
    let action: AuditAction
    let target: String
    var note: String? = nil
}
nonisolated enum CommandResult { case committed, replayed }

private nonisolated final class Box<T> { var value: T; init(_ v: T) { value = v } }

/// Lõi dùng chung: phiên đăng nhập, phân quyền, đọc dữ liệu và chạy lệnh nguyên tử.
nonisolated final class LibraryCore {
    let store: DocumentStore
    var now: () -> Date = { Date() }
    var user: LibraryUser?

    init(store: DocumentStore) { self.store = store }
    var today: Int64 { LibraryDate.day(of: now()) }

    func signedIn() throws -> LibraryUser {
        guard let user else { throw LibraryError.notSignedIn }
        guard user.isActive else { throw LibraryError.inactiveAccount }
        return user
    }
    @discardableResult
    func require(_ permission: Permission, _ action: String) throws -> LibraryUser {
        let user = try signedIn()
        guard user.can(permission) else { throw LibraryError.unauthorized(action: action, role: user.role.rawValue) }
        return user
    }
    /// Borrower chỉ xem dữ liệu của chính mình.
    func requireAccess(toBorrower borrowerId: String) throws {
        let user = try signedIn()
        guard user.canManageTransactions() || user.borrowerId == borrowerId else {
            throw LibraryError.unauthorized(action: "View another borrower's data", role: user.role.rawValue)
        }
    }

    func load<T: DocumentModel>(_ type: T.Type, _ id: String) async throws -> T {
        guard let f = try await store.get(T.collection, id) else { throw LibraryError.notFound("\(T.collection)/\(id)") }
        return try T(id: id, fields: f)
    }
    func list<T: DocumentModel>(_ type: T.Type, where equals: Fields = [:]) async throws -> [T] {
        try await store.query(T.collection, where: equals).map { try T(id: $0.id, fields: $0.data) }
    }

    /// `body` đọc → ghi và trả về field bổ sung cho biên nhận. Tất cả commit cùng nhau hoặc không gì cả.
    @discardableResult
    func execute(_ receipts: [Receipt], body: @escaping (StoreTransaction) throws -> Fields) async throws -> CommandResult {
        let actor = try signedIn().id
        guard !receipts.isEmpty, Set(receipts.map(\.op)).count == receipts.count else { throw LibraryError.invalidValue("Receipt IDs") }
        for r in receipts {
            try Validators.id(r.op, max: 64, field: "Command ID")
            try Validators.id(r.target)
        }
        let result = Box(CommandResult.committed)
        do {
            try await store.transaction { tx in
                let existing = try receipts.map { try tx.get("auditLogs", $0.op) }
                if existing.contains(where: { $0 != nil }) {
                    try Self.match(existing, receipts, actor: actor)
                    result.value = .replayed
                    return
                }
                result.value = .committed
                let extra = try body(tx)
                for r in receipts {
                    var f: Fields = ["action": .string(r.action.rawValue), "actorUid": .string(actor),
                                     "targetId": .string(r.target), "createdAt": .serverTime,
                                     "note": .opt(r.note), "beforeDue": .null, "afterDue": .null]
                    f.merge(extra) { _, new in new }
                    try tx.create("auditLogs", r.op, f)
                }
            }
        } catch {
            // Rules có thể từ chối lượt gửi trùng trước khi SDK retry → đọc lại biên nhận để đối chiếu.
            var found: [Fields?] = []
            for r in receipts { found.append((try? await store.get("auditLogs", r.op)) ?? nil) }
            guard (try? Self.match(found, receipts, actor: actor)) != nil else { throw error }
            return .replayed
        }
        return result.value
    }

    private static func match(_ found: [Fields?], _ receipts: [Receipt], actor: String) throws {
        for (f, r) in zip(found, receipts) {
            guard let f, f.str("actorUid") == actor, f.str("action") == r.action.rawValue,
                  f.str("targetId") == r.target else {
                throw LibraryError.conflict("this command ID was used for a different operation")
            }
        }
    }
}

nonisolated extension StoreTransaction {
    func require<T: DocumentModel>(_ type: T.Type, _ id: String) throws -> T {
        guard let f = try get(T.collection, id) else { throw LibraryError.notFound("\(T.collection)/\(id)") }
        return try T(id: id, fields: f)
    }
}
