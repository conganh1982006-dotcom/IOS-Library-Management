import SwiftUI

/// Người mượn trả tiền phạt. Trả từng phần cũng được, nhưng không trả quá số còn nợ.
struct PayDialog: View {
    let fine: Fine
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var amountText: String

    init(fine: Fine) {
        self.fine = fine
        _amountText = State(initialValue: String(fine.remaining))
    }

    private var amount: Int { Int(amountText) ?? 0 }
    private var isTooMuch: Bool { amount > fine.remaining }

    var body: some View {
        DialogCard(icon: "d-letter", title: t("Pay this fee", "Trả khoản phí"),
                   message: t("\(store.book(fine.bookID).title)\nLeft to pay: \(fine.remaining.vnd)",
                              "\(store.book(fine.bookID).title)\nCòn phải trả: \(fine.remaining.vnd)")) {
            CrayonField(prompt: "0", text: $amountText, kind: .number, title: t("Amount (₫)", "Số tiền (₫)"))
                .multilineTextAlignment(.leading)
            if isTooMuch {
                StatusText(t("That is more than you owe.", "Nhiều hơn số tiền còn nợ."), .bad)
            }
            SoftText(t("Give the money at the desk. Your debt goes down after staff confirm it.",
                       "Đưa tiền ở quầy. Nợ giảm sau khi nhân viên xác nhận."), size: 15)
            CrayonButton(t("Pay \(amount.vnd)", "Trả \(amount.vnd)")) {
                router.dialog = nil
                store.startPayment(for: fine, amount: amount) {
                    router.say(t("Sent to the staff to confirm", "Đã gửi nhân viên xác nhận"))
                }
            }
            .disabled(amount <= 0 || isTooMuch)
            .padding(.top, 6)
            CrayonButton(t("Cancel", "Hủy"), .paper) { router.dialog = nil }
        }
    }
}

struct ClearDebtDialog: View {
    let person: Person
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var reason = ""

    private var cleanReason: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let amount = store.settledDebt(of: person.id)

        DialogCard(icon: "d-pencil", title: t("Clear this debt?", "Xóa khoản nợ này?"),
                   message: "\(person.name), \(amount.vnd)\n"
                    + t("The reason is kept in the history.", "Lý do được lưu trong lịch sử.")) {
            CrayonField(prompt: t("Reason", "Lý do"), text: $reason, kind: .long(2...4))
                .multilineTextAlignment(.leading)
                .padding(.bottom, 6)
            CrayonButton(t("Clear debt", "Xóa nợ"), .reject) {
                let why = cleanReason
                router.dialog = nil
                router.depart(person.id, stamp: "d-check") {
                    store.clearDebt(of: person.id, reason: why)
                    router.say(t("\(amount.vnd) cleared for \(person.name)", "Đã xóa \(amount.vnd) cho \(person.name)"))
                }
            }
            .disabled(cleanReason.isEmpty)
            CrayonButton(t("Cancel", "Hủy"), .paper) { router.dialog = nil }
        }
    }
}
