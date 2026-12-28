import Foundation

/// Thanh toán mô phỏng 2 bước: khởi tạo PENDING → một Staff/Admin KHÁC xác nhận.
nonisolated final class PaymentService {
    private let core: LibraryCore
    init(core: LibraryCore) { self.core = core }

    func payments(borrowerId: String? = nil) async throws -> [FinePayment] {
        if let borrowerId {
            try core.requireAccess(toBorrower: borrowerId)
            return try await core.list(FinePayment.self, where: ["borrowerId": .string(borrowerId)])
        }
        try core.require(.handleCirculation, "View all payments")
        return try await core.list(FinePayment.self)
    }

    /// PENDING chưa làm giảm nợ. paymentId = op.
    @discardableResult
    func initiate(fineId: String, amount: Int64, op: String) async throws -> String {
        let user = try core.require(.initiatePayment, "Pay a fine")
        guard amount > 0 else { throw LibraryError.invalidValue("Payment amount") }
        let result = try await core.execute([Receipt(op: op, action: .payStart, target: op)]) { [core] tx in
            let fine = try tx.require(MCFine.self, fineId)
            try core.requireAccess(toBorrower: fine.borrowerId)
            guard amount <= fine.outstandingVnd else { throw LibraryError.overpayment(maxDue: fine.outstandingVnd) }
            try tx.create("finePayments", op, [
                "fineId": .string(fineId), "borrowerId": .string(fine.borrowerId), "initiatedBy": .string(user.id),
                "lastOp": .string(op), "amountVnd": .int(amount), "state": .string(PaymentState.pending.rawValue),
                "mode": .string("SIMULATED"), "confirmedBy": .null, "createdAt": .serverTime, "confirmedAt": .null])
            return [:]
        }
        if result == .replayed {   // cùng ID phải cùng fine và cùng số tiền
            let p = try await core.load(FinePayment.self, op)
            guard p.fineId == fineId, p.amountVnd == amount else {
                throw LibraryError.conflict("this payment ID has a different amount")
            }
        }
        return op
    }

    func confirm(paymentId: String, op: String) async throws {
        let actor = try core.require(.handleCirculation, "Confirm a payment").id
        try await core.execute([Receipt(op: op, action: .confirm, target: paymentId)]) { tx in
            let p = try tx.require(FinePayment.self, paymentId)
            let fine = try tx.require(MCFine.self, p.fineId)
            guard p.state == .pending else { throw LibraryError.invalidState("Payment is already \(p.state.rawValue)") }
            guard p.initiatedBy != actor else { throw LibraryError.selfConfirm }
            guard p.amountVnd <= fine.outstandingVnd else { throw LibraryError.overpayment(maxDue: fine.outstandingVnd) }
            try tx.update("finePayments", paymentId, [
                "state": .string(PaymentState.success.rawValue), "confirmedBy": .string(actor),
                "confirmedAt": .serverTime, "lastOp": .string(op)])
            try tx.update("fines", fine.id, [
                "paidVnd": .int(fine.paidVnd + p.amountVnd), "lastPayment": .string(paymentId), "lastOp": .string(op)])
            return [:]
        }
    }
}
