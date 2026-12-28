import Foundation

nonisolated struct DebtSummary: Equatable {
    var outstandingVnd: Int64 = 0        // fine đã lập → được thanh toán
    var estimatedOverdueVnd: Int64 = 0   // tạm tính của sách chưa trả → CHƯA thanh toán
}

nonisolated final class FineService {
    private let core: LibraryCore
    init(core: LibraryCore) { self.core = core }

    func fines(borrowerId: String? = nil) async throws -> [MCFine] {
        if let borrowerId {
            try core.requireAccess(toBorrower: borrowerId)
            return try await core.list(MCFine.self, where: ["borrowerId": .string(borrowerId)])
        }
        try core.require(.handleCirculation, "View all fines")
        return try await core.list(MCFine.self)
    }

    /// Chỉ đọc: không tạo record nào.
    func summary(borrowerId: String) async throws -> DebtSummary {
        var result = DebtSummary()
        result.outstandingVnd = try await fines(borrowerId: borrowerId).reduce(0) { $0 + $1.outstandingVnd }
        let items = try await core.list(MCLoanItem.self, where: ["borrowerId": .string(borrowerId),
                                                              "state": .string(LoanState.active.rawValue)])
        var tickets: [String: MCLoanTicket] = [:]
        for item in items {
            if tickets[item.ticketId] == nil { tickets[item.ticketId] = try await core.load(MCLoanTicket.self, item.ticketId) }
            guard let policy = tickets[item.ticketId]?.policy else { continue }
            result.estimatedOverdueVnd += OverdueCharge(dueDay: item.dueDay, today: core.today, policy: policy).amountVnd
        }
        return result
    }

    static func newFine(item: MCLoanItem, kind: FineKind, amount: Int64, reason: String,
                        reportId: String?, op: String) -> Fields {
        ["borrowerId": .string(item.borrowerId), "loanItemId": .string(item.id), "reason": .string(reason),
         "lastOp": .string(op), "damageReportId": .opt(reportId), "lastPayment": .null,
         "kind": .string(kind.rawValue), "originalVnd": .int(amount), "paidVnd": .int(0),
         "waivedVnd": .int(0), "assessedAt": .serverTime]
    }

    /// Phí đền thủ công. DAMAGE cần reportId; LOST_BOOK cần item đã đóng LOST. Mỗi nguyên nhân 1 khoản.
    @discardableResult
    func assess(itemId: String, reportId: String? = nil, charge: CompensationCharge,
                reason: String, op: String) async throws -> String {
        try core.require(.handleCirculation, "Assess a fine")
        guard charge.assessedVnd > 0 else { throw LibraryError.invalidValue("Amount") }
        let why = try Validators.text(reason, "Reason")
        let fineId = reportId.map { "\($0)_damage" } ?? "\(itemId)_lost"
        try await core.execute([Receipt(op: op, action: .assess, target: fineId, note: why)]) { tx in
            let item = try tx.require(MCLoanItem.self, itemId)
            if let reportId {
                guard try tx.require(DamageReport.self, reportId).loanItemId == itemId else {
                    throw LibraryError.invalidState("The damage report does not belong to this loan")
                }
            } else if item.state != .lost {
                throw LibraryError.invalidState("A lost-book fee needs a loan closed as LOST")
            }
            guard try tx.get("fines", fineId) == nil else { throw LibraryError.alreadyExists("This fine") }
            try tx.create("fines", fineId, Self.newFine(
                item: item, kind: reportId == nil ? .lostBook : .damage, amount: charge.assessedVnd,
                reason: why, reportId: reportId, op: op))
            return [:]
        }
        return fineId
    }

    /// Miễn thêm `amount` VND (không vượt dư nợ). Không đổi số gốc hay số đã trả.
    func waive(fineId: String, amount: Int64, reason: String, op: String) async throws {
        try core.require(.handleCirculation, "Waive a fine")
        let why = try Validators.text(reason, "Reason")
        guard amount > 0 else { throw LibraryError.invalidValue("Waiver amount") }
        try await core.execute([Receipt(op: op, action: .waive, target: fineId, note: why)]) { tx in
            let fine = try tx.require(MCFine.self, fineId)
            guard amount <= fine.outstandingVnd else { throw LibraryError.overpayment(maxDue: fine.outstandingVnd) }
            let after = fine.waivedVnd + amount
            try tx.update("fines", fineId, ["waivedVnd": .int(after), "lastOp": .string(op)])
            return ["beforeWaived": .int(fine.waivedVnd), "afterWaived": .int(after)]
        }
    }
}
