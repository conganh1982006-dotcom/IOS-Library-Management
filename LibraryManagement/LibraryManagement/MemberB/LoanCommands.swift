import Foundation

nonisolated enum RequestDecision: String, Codable {
    case approve = "APPROVE"
    case reject = "REJECT"
    case cancel = "CANCEL"
}
nonisolated enum CloseMode: String, Codable {
    case clean = "RETURN"
    case damaged = "RETURN_DAMAGED"
    case lost = "LOST"
}
nonisolated enum LoanAction: Codable {
    case submit(borrower: String, books: [String])
    case decide(request: String, decision: RequestDecision, reason: String?)
    case checkout(borrower: String, books: [String], copies: [String], request: String?)
    case renew(item: String, expectedDue: Int64)
    case close(items: [String], mode: CloseMode, reason: String?)
}

// Created once per user intent, before any asynchronous work or transaction retries.
nonisolated struct LoanCommand: Identifiable, Codable {
    let id: String
    let uid: String
    let action: LoanAction
    init(uid: String, action: LoanAction) {
        self.id = UUID().uuidString.lowercased()
        self.uid = uid
        self.action = action
    }
    func validate() throws {
        guard UUID(uuidString: id) != nil else { throw LoanProblem.invalid }
        var ids: [String] = []
        func validReason(_ s: String?) -> Bool {
            guard let s else { return true }
            return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && s.unicodeScalars.count <= 500
        }
        switch action {
        case .submit(let b, let books):
            guard (1...2).contains(books.count) else { throw LoanProblem.cart }
            ids = [b] + books
        case .decide(let r, let d, let reason):
            guard validReason(reason), d == .reject || reason == nil else { throw LoanProblem.invalid }
            ids = [r]
        case .checkout(let b, let books, let copies, let r):
            guard (1...2).contains(books.count), books.count == copies.count,
                Set(copies).count == copies.count
            else { throw LoanProblem.cart }
            ids = [b] + books + copies
            if let r { ids.append(r) }
        case .renew(let item, _): ids = [item]
        case .close(let items, let mode, let reason):
            guard (1...2).contains(items.count), Set(items).count == items.count,
                validReason(reason), (mode == .damaged) == (reason != nil)
            else { throw LoanProblem.invalid }
            if items.count == 2 && mode != .clean { throw LoanProblem.separate }
            ids = items
        }
        for key in ids {
            guard !key.isEmpty, key.utf8.count <= 128,
                key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
            else { throw LoanProblem.invalid }
        }
    }
    var receipts: [LoanReceipt] {
        switch action {
        case .submit: return [LoanReceipt(id, "SUBMIT", id)]
        case .decide(let r, let d, let n): return [LoanReceipt(id, d.rawValue, r, note: n)]
        case .checkout: return [LoanReceipt(id, "CHECKOUT", id)]
        case .renew(let i, let d): return [LoanReceipt(id, "RENEW", i, before: d)]
        case .close(let ids, let mode, let reason):
            return ids.enumerated().map { offset, item in
                LoanReceipt(
                    offset == 0 ? id : id + "_1", mode.rawValue, item,
                    note: ids.count == 2 ? "pair:" + ids.joined(separator: ",") : reason)
            }
        }
    }
}
nonisolated struct LoanReceipt {
    let id, action, target: String
    let note: String?
    let before: Int64?
    init(_ id: String, _ action: String, _ target: String, note: String? = nil, before: Int64? = nil) {
        self.id = id
        self.action = action
        self.target = target
        self.note = note
        self.before = before
    }
    func verify(_ data: [String: Any], actor: String) throws {
        guard data["actorUid"] as? String == actor, data["action"] as? String == action,
            data["targetId"] as? String == target, data["note"] as? String == note,
            (data["beforeDue"] as? NSNumber)?.int64Value == before
        else { throw LoanProblem.stale }
    }
}
nonisolated struct LoanWrite {
    let path: String
    let data: [String: Any]
    let update: Bool
    init(_ path: String, _ data: [String: Any], update: Bool = false) {
        self.path = path
        self.data = data
        self.update = update
    }
}

// Pure Swift. Each array is one atomic commit, with explicit nulls for the exact-key rules.
nonisolated struct LoanPlan {
    let command: LoanCommand
    let today: Int64
    let timestamp: Any
    private var actor: String { command.uid }
    private var op: String { command.id }
    private func nullable<T>(_ value: T?) -> Any { value.map { $0 as Any } ?? NSNull() }
    private func audit(_ index: Int = 0, after: Int64? = nil) -> LoanWrite {
        let r = command.receipts[index]
        return LoanWrite(
            "auditLogs/" + r.id,
            [
                "action": r.action, "actorUid": actor, "targetId": r.target, "createdAt": timestamp,
                "note": nullable(r.note), "beforeDue": nullable(r.before), "afterDue": nullable(after),
            ])
    }

    func submit() throws -> [LoanWrite] {
        try command.validate()
        guard case .submit(let b, let books) = command.action else { throw LoanProblem.invalid }
        return [
            audit(),
            LoanWrite(
                "borrowRequests/" + op,
                [
                    "borrowerId": b, "bookIds": books, "status": "PENDING", "createdBy": actor,
                    "createdAt": timestamp, "handledBy": NSNull(), "handledAt": NSNull(),
                    "rejectionReason": NSNull(), "ticketId": NSNull(), "lastOp": op,
                ]),
        ]
    }

    func decide(_ request: BorrowRequest) throws -> [LoanWrite] {
        try command.validate()
        guard case .decide(let id, let d, let reason) = command.action, id == request.id,
            request.status == "PENDING" || (request.status == "APPROVED" && d == .cancel)
        else { throw LoanProblem.stale }
        var fields: [String: Any] = ["lastOp": op]
        if d == .cancel {
            fields["status"] = "CANCELLED"
        } else {
            fields["status"] = d == .approve ? "APPROVED" : "REJECTED"
            fields["handledBy"] = actor
            fields["handledAt"] = timestamp
            fields["rejectionReason"] = nullable(reason)
        }
        return [audit(), LoanWrite("borrowRequests/" + id, fields, update: true)]
    }

    func checkout(scans: [BookCopy], approved: BorrowRequest?, policy: [String: Any]) throws -> [LoanWrite] {
        try command.validate()
        guard case .checkout(let b, let books, let copies, let request) = command.action,
            let days = (policy["loanDays"] as? NSNumber)?.int64Value, (1...36500).contains(days)
        else { throw LoanProblem.data }
        guard request == approved?.id else { throw LoanProblem.stale }
        if let approved {
            guard approved.status == "APPROVED", approved.borrowerId == b, approved.bookIds == books
            else { throw LoanProblem.stale }
        }
        guard scans.map(\.id) == copies, scans.map(\.bookId) == books,
            scans.allSatisfy({ $0.status == "AVAILABLE" && $0.openIssues == 0 && $0.activeLoanItemId == nil })
        else { throw LoanProblem.stock }
        let due = today + days
        var writes = [
            audit(),
            LoanWrite(
                "loanTickets/" + op,
                [
                    "borrowerId": b, "requestId": nullable(request), "issuedBy": actor,
                    "createdAt": timestamp,
                    "issuedDay": today, "policy": policy, "copyIds": copies, "bookIds": books, "lastOp": op,
                ]),
        ]
        for (slot, copy) in scans.enumerated() {
            let item = op + "_" + String(slot)
            writes.append(
                LoanWrite(
                    "loanItems/" + item,
                    [
                        "ticketId": op, "slot": slot, "copyId": copy.id, "bookId": copy.bookId,
                        "borrowerId": b, "originalDueDay": due, "dueDay": due, "state": "ACTIVE",
                        "renewals": 0, "closedDay": NSNull(), "closedBy": NSNull(), "closeMode": NSNull(),
                        "lastOp": op,
                    ]))
            writes.append(
                LoanWrite(
                    "copies/" + copy.id,
                    [
                        "status": "BORROWED", "activeLoanItemId": item, "lastOp": op,
                    ], update: true))
        }
        if let request {
            writes.append(
                LoanWrite(
                    "borrowRequests/" + request,
                    [
                        "status": "FULFILLED", "ticketId": op, "lastOp": op,
                    ], update: true))
        }
        return writes
    }

    func renew(_ item: LoanItem, ticket: LoanTicket) throws -> [LoanWrite] {
        guard case .renew(let id, let due) = command.action, item.id == id, item.ticketId == ticket.id,
            item.state == "ACTIVE", item.dueDay == due, today >= ticket.issuedDay
        else { throw LoanProblem.stale }
        guard today <= due else { throw LoanProblem.overdue }
        let after = due + ticket.policy.renewalDays
        return [
            audit(after: after),
            LoanWrite(
                "loanItems/" + id,
                [
                    "dueDay": after, "renewals": item.renewals + 1, "lastOp": op,
                ], update: true),
        ]
    }

    func close(_ items: [LoanItem], tickets: [String: LoanTicket], copies: [BookCopy]) throws -> [LoanWrite] {
        try command.validate()
        guard case .close(let ids, let mode, let reason) = command.action, ids == items.map(\.id),
            copies.map(\.id) == items.map(\.copyId)
        else { throw LoanProblem.stale }
        if items.count == 2
            && (items[0].borrowerId != items[1].borrowerId || items.contains { $0.dueDay < today })
        {
            throw LoanProblem.separate
        }
        var writes: [LoanWrite] = []
        for (i, item) in items.enumerated() {
            guard item.state == "ACTIVE", copies[i].status == "BORROWED",
                copies[i].activeLoanItemId == item.id, let ticket = tickets[item.ticketId],
                ticket.borrowerId == item.borrowerId, today >= ticket.issuedDay
            else { throw LoanProblem.stale }
            let key = command.receipts[i].id
            let late = ticket.policy.fee(due: item.dueDay, on: today)
            writes.append(audit(i))
            writes.append(
                LoanWrite(
                    "loanItems/" + item.id,
                    [
                        "state": mode == .lost ? "LOST" : "RETURNED", "closedDay": today,
                        "closedBy": actor, "closeMode": mode.rawValue, "lastOp": key,
                    ], update: true))
            var fields: [String: Any] = [
                "status": mode == .lost ? "LOST" : "AVAILABLE",
                "activeLoanItemId": NSNull(), "lastOp": key,
            ]
            if mode == .damaged, let reason {
                fields["status"] = "DAMAGED"
                fields["openIssues"] = 1
                fields["lastIssue"] = key
                writes.append(
                    LoanWrite(
                        "damageReports/" + key,
                        [
                            "copyId": item.copyId, "loanItemId": item.id, "batchId": key, "reason": reason,
                            "damageType": NSNull(), "severity": NSNull(), "state": "OPEN",
                            "reportedBy": actor,
                            "reportedAt": timestamp, "resolvedBy": NSNull(), "resolvedAt": NSNull(),
                            "resolution": NSNull(), "repairCost": NSNull(), "lastOp": key,
                        ]))
            }
            writes.append(LoanWrite("copies/" + item.copyId, fields, update: true))
            if late > 0 {
                writes.append(
                    LoanWrite(
                        "fines/" + item.id + "_late",
                        [
                            "borrowerId": item.borrowerId, "loanItemId": item.id, "damageReportId": NSNull(),
                            "kind": "OVERDUE", "reason": "Trả quá hạn", "originalVnd": late, "waivedVnd": 0,
                            "paidVnd": 0, "assessedAt": timestamp, "lastOp": key, "lastPayment": NSNull(),
                        ]))
            }
        }
        return writes
    }
}
