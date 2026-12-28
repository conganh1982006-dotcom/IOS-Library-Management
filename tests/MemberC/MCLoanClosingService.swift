import Foundation

nonisolated enum MCCloseMode {
    case normal
    case damaged(reason: String, type: String?, severity: String?)
    case lost
}

/// Đóng một lượt mượn: trả lành / trả hỏng / báo mất. Phạt trễ được lập trong CÙNG commit.
/// (Checkout / renew / request thuộc phần khác, không định nghĩa ở đây.)
nonisolated final class LoanClosingService {
    private let core: LibraryCore
    init(core: LibraryCore) { self.core = core }

    func activeItems(borrowerId: String? = nil) async throws -> [MCLoanItem] {
        var filter: Fields = ["state": .string(LoanState.active.rawValue)]
        if let borrowerId {
            try core.requireAccess(toBorrower: borrowerId)
            filter["borrowerId"] = .string(borrowerId)
        } else {
            try core.require(.handleCirculation, "View all loans")
        }
        return try await core.list(MCLoanItem.self, where: filter).sorted { $0.dueDay < $1.dueDay }
    }

    func close(itemId: String, mode: MCCloseMode, op: String) async throws {
        let actor = try core.require(.handleCirculation, "Close a loan").id
        let action: AuditAction, closeMode: String
        var damage: (reason: String, type: String?, severity: String?)?
        switch mode {
        case .normal: action = .returnBook; closeMode = "RETURN"
        case .damaged(let r, let t, let s):
            action = .returnDamaged; closeMode = "RETURN_DAMAGED"
            damage = (try Validators.text(r, "Damage reason"), t, s)
        case .lost: action = .lost; closeMode = "LOST"
        }
        let today = core.today

        try await core.execute([Receipt(op: op, action: action, target: itemId)]) { tx in
            let item = try tx.require(MCLoanItem.self, itemId)
            let ticket = try tx.require(MCLoanTicket.self, item.ticketId)
            let copy = try tx.require(MCBookCopy.self, item.copyId)
            guard item.state == .active else { throw LibraryError.invalidState("This loan item is already closed") }
            guard copy.activeLoanItemId == itemId, copy.status == .borrowed else {
                throw LibraryError.conflict("the copy no longer points to this loan")
            }

            let isLost = action == .lost
            try tx.update("loanItems", itemId, [
                "state": .string((isLost ? LoanState.lost : .returned).rawValue),
                "closedDay": .int(today), "closedBy": .string(actor), "closeMode": .string(closeMode),
                "lastOp": .string(op)])

            var copyUpdate: Fields = ["activeLoanItemId": .null, "lastOp": .string(op),
                                      "status": .string((isLost ? MCCopyStatus.lost : .available).rawValue)]
            if let damage {
                copyUpdate["status"] = .string(MCCopyStatus.damaged.rawValue)
                copyUpdate["openIssues"] = .int(copy.openIssues + 1)
                copyUpdate["lastIssue"] = .string(op)
                try tx.create("damageReports", op, DamageService.newReport(
                    copyId: copy.id, batchId: op, reason: damage.reason, actor: actor, loanItemId: itemId,
                    type: damage.type, severity: damage.severity, op: op))
            }
            try tx.update("copies", copy.id, copyUpdate)

            let charge = OverdueCharge(dueDay: item.dueDay, today: today, policy: ticket.policy)
            if charge.amountVnd > 0 {
                try tx.create("fines", "\(itemId)_late", FineService.newFine(
                    item: item, kind: .overdue, amount: charge.amountVnd,
                    reason: "Returned \(charge.lateDays) day(s) late", reportId: nil, op: op))
            }
            return [:]
        }
    }
}
