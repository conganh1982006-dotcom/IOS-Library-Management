import Foundation

nonisolated struct DashboardStats: Equatable {
    struct Row: Equatable, Identifiable { let id, title: String; let count: Int }
    var totalCopies = 0, available = 0, borrowed = 0, damaged = 0, lost = 0, retired = 0
    var overdueLoans = 0, pendingPayments = 0
    var outstandingVnd: Int64 = 0, collectedVnd: Int64 = 0
    var damagedByTitle: [Row] = []
    var topBorrowed: [Row] = []

    /// Hàm thuần: một cuốn có nhiều issue vẫn chỉ tính 1 (đếm theo status của copy).
    static func compute(books: [MCBook], copies: [MCBookCopy], items: [MCLoanItem], fines: [MCFine],
                        payments: [FinePayment], today: Int64) -> DashboardStats {
        var s = DashboardStats()
        let titles = Dictionary(uniqueKeysWithValues: books.map { ($0.id, $0.title) })
        func rows(_ ids: [String]) -> [Row] {
            Dictionary(grouping: ids, by: { $0 })
                .map { Row(id: $0.key, title: titles[$0.key] ?? $0.key, count: $0.value.count) }
                .sorted { ($0.count, $1.title) > ($1.count, $0.title) }
        }
        let damaged = copies.filter { $0.status == .damaged || $0.status == .underRepair }
        s.totalCopies = copies.count
        s.available = copies.filter { $0.status == .available }.count
        s.borrowed = copies.filter { $0.status == .borrowed }.count
        s.lost = copies.filter { $0.status == .lost }.count
        s.retired = copies.filter { $0.status == .retired }.count
        s.damaged = damaged.count
        s.damagedByTitle = rows(damaged.map(\.bookId))
        s.topBorrowed = Array(rows(items.map(\.bookId)).prefix(5))
        s.overdueLoans = items.filter { $0.state == .active && $0.dueDay < today }.count
        s.outstandingVnd = fines.reduce(0) { $0 + $1.outstandingVnd }
        s.collectedVnd = fines.reduce(0) { $0 + $1.paidVnd }
        s.pendingPayments = payments.filter { $0.state == .pending }.count
        return s
    }
}

/// Thống kê và cấu hình chính sách mượn.
nonisolated final class DashboardService {
    private let core: LibraryCore
    init(core: LibraryCore) { self.core = core }

    func stats() async throws -> DashboardStats {
        try core.require(.handleCirculation, "View the dashboard")
        return .compute(books: try await core.list(MCBook.self), copies: try await core.list(MCBookCopy.self),
                        items: try await core.list(MCLoanItem.self), fines: try await core.list(MCFine.self),
                        payments: try await core.list(FinePayment.self), today: core.today)
    }
    func policy() async throws -> LibrarySettings {
        guard let f = try await core.store.get("settings", "default") else { throw LibraryError.notFound("Policy") }
        return try LibrarySettings(fields: f)
    }
    /// Chỉ áp dụng cho phiếu mượn mới; phiếu cũ giữ snapshot.
    func updatePolicy(_ new: LibrarySettings, op: String) async throws {
        let actor = try core.require(.managePolicy, "Change the library policy").id
        guard new.isValid else { throw LibraryError.invalidValue("Policy value") }
        try await core.execute([Receipt(op: op, action: .policy, target: "default")]) { tx in
            guard let before = try tx.get("settings", "default") else { throw LibraryError.notFound("Policy") }
            var changes = new.fields
            changes["updatedBy"] = .string(actor)
            changes["lastOp"] = .string(op)
            try tx.update("settings", "default", changes)
            return ["beforePolicy": .map(before), "afterPolicy": .map(before.merging(changes) { _, v in v })]
        }
    }
}
