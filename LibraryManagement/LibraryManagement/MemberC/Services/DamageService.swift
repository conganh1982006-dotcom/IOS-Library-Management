import Foundation

nonisolated struct DamageEntry {
    let copyId: String
    let reason: String
    var damageType: String? = nil
    var severity: String? = nil
    var op = Validators.newID()      // cũng là reportId
}

/// Vòng đời hư hỏng: OPEN → REPAIRING → RESOLVED (hoặc OPEN → RESOLVED).
nonisolated final class DamageService {
    private let core: LibraryCore
    init(core: LibraryCore) { self.core = core }

    func reports(copyId: String? = nil) async throws -> [DamageReport] {
        try core.require(.handleCirculation, "View damage reports")
        return try await core.list(DamageReport.self, where: copyId.map { ["copyId": .string($0)] } ?? [:])
    }

    /// Báo hỏng 1–2 cuốn đang ở kho trong cùng một commit.
    func report(_ entries: [DamageEntry], batchId: String = Validators.newID()) async throws {
        let actor = try core.require(.handleCirculation, "Report damage").id
        try Validators.id(batchId)
        let (clean, receipts) = try Self.prepare(entries)
        try await core.execute(receipts) { tx in
            let copies = try entries.map { try tx.require(MCBookCopy.self, $0.copyId) }
            for ((entry, reason), copy) in zip(clean, copies) {
                guard [.available, .damaged, .underRepair].contains(copy.status) else {
                    throw LibraryError.invalidState("Copy \(copy.id) is \(copy.status.rawValue); only copies in the library can be reported")
                }
                try tx.create("damageReports", entry.op, Self.newReport(
                    copyId: copy.id, batchId: batchId, reason: reason, actor: actor, loanItemId: nil,
                    type: entry.damageType, severity: entry.severity, op: entry.op))
                let open = copy.openIssues + 1
                try tx.update("copies", copy.id, [
                    "status": .string(copy.status.afterIssues(open: open, repairing: copy.repairingIssues).rawValue),
                    "openIssues": .int(open), "lastIssue": .string(entry.op), "lastOp": .string(entry.op)])
            }
            return [:]
        }
    }

    /// Kiểm tra lô (phần đồng bộ, tách riêng khỏi hàm async).
    private static func prepare(_ entries: [DamageEntry]) throws -> ([(DamageEntry, String)], [Receipt]) {
        guard (1...2).contains(entries.count), Set(entries.map(\.copyId)).count == entries.count,
              Set(entries.map(\.op)).count == entries.count else {
            throw LibraryError.invalidValue("Batch (1–2 different copies)")
        }
        let clean = try entries.map { ($0, try Validators.text($0.reason, "Reason")) }
        return (clean, entries.map { Receipt(op: $0.op, action: .damage, target: $0.op) })
    }

    static func newReport(copyId: String, batchId: String, reason: String, actor: String, loanItemId: String?,
                          type: String?, severity: String?, op: String) -> Fields {
        ["copyId": .string(copyId), "batchId": .string(batchId), "reason": .string(reason),
         "reportedBy": .string(actor), "lastOp": .string(op), "loanItemId": .opt(loanItemId),
         "damageType": .opt(type), "severity": .opt(severity), "resolvedBy": .null, "resolution": .null,
         "repairCost": .null, "state": .string(IssueState.open.rawValue),
         "reportedAt": .serverTime, "resolvedAt": .null]
    }

    func startRepair(reportId: String, op: String) async throws {
        try core.require(.handleCirculation, "Start a repair")
        try await core.execute([Receipt(op: op, action: .startRepair, target: reportId)]) { tx in
            let report = try tx.require(DamageReport.self, reportId)
            let copy = try tx.require(MCBookCopy.self, report.copyId)
            guard report.state == .open else { throw LibraryError.invalidState("Only an OPEN issue can start repair") }
            guard copy.status != .lost, copy.status != .retired else {
                throw LibraryError.invalidState("Copy is \(copy.status.rawValue) and cannot be repaired")
            }
            let repairing = copy.repairingIssues + 1
            try tx.update("damageReports", reportId, ["state": .string(IssueState.repairing.rawValue), "lastOp": .string(op)])
            try tx.update("copies", copy.id, [
                "status": .string(copy.status.afterIssues(open: copy.openIssues, repairing: repairing).rawValue),
                "repairingIssues": .int(repairing), "lastIssue": .string(reportId), "lastOp": .string(op)])
            return [:]
        }
    }

    /// Cuốn chỉ về AVAILABLE khi HẾT issue. `repairCost` là chi phí của thư viện, không tự thành nợ.
    func resolve(reportId: String, resolution: String, repairCost: Int64? = nil, op: String) async throws {
        let actor = try core.require(.handleCirculation, "Resolve a damage issue").id
        let text = try Validators.text(resolution, "Resolution")
        if let repairCost, repairCost < 0 { throw LibraryError.invalidValue("Repair cost") }
        try await core.execute([Receipt(op: op, action: .resolve, target: reportId)]) { tx in
            let report = try tx.require(DamageReport.self, reportId)
            let copy = try tx.require(MCBookCopy.self, report.copyId)
            guard report.state != .resolved else { throw LibraryError.invalidState("This issue is already resolved") }
            let open = max(0, copy.openIssues - 1)
            let repairing = max(0, copy.repairingIssues - (report.state == .repairing ? 1 : 0))
            try tx.update("damageReports", reportId, [
                "state": .string(IssueState.resolved.rawValue), "resolution": .string(text),
                "repairCost": .opt(repairCost), "resolvedBy": .string(actor), "resolvedAt": .serverTime,
                "lastOp": .string(op)])
            try tx.update("copies", copy.id, [
                "status": .string(copy.status.afterIssues(open: open, repairing: repairing).rawValue),
                "openIssues": .int(open), "repairingIssues": .int(repairing),
                "lastIssue": .string(reportId), "lastOp": .string(op)])
            return [:]
        }
    }
}
