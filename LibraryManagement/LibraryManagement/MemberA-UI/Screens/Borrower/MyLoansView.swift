import SwiftUI

struct MyLoansView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var showsPast = false

    private var loans: [Loan] { store.loansByDueDate.filter { $0.personID == store.myID } }
    private var requests: [LibraryRequest] { store.requests.filter { $0.personID == store.myID } }
    private var past: [PastLoan] { store.past.filter { $0.personID == store.myID } }
    private var mails: [LibraryMail] { store.mails.filter { $0.personID == store.myID } }

    var body: some View {
        LibraryPage(title: t("My Loans", "Sách của tôi")) {
            IDCard().rises(1)
            MyFees().rises(2)
            ForEach(mails) { mail in
                Card {
                    Text(t("Email from the library", "Mail từ thư viện")).font(LibraryFont.title(18))
                    Text(mail.text).font(LibraryFont.body())
                    CrayonButton(t("Got it", "Đã hiểu"), .sky, isSmall: true) {
                        withAnimation(.hop) { store.close(mail) }
                    }
                }
                .rises(3)
            }
            HStack(spacing: 12) {
                half(t("Reading now", "Đang đọc"), isPast: false)
                half(t("Read before", "Đã đọc"), isPast: true)
            }
            .rises(3)
            if showsPast { pastList } else { currentList }
        }
    }

    private func half(_ title: String, isPast: Bool) -> some View {
        CrayonButton(title, showsPast == isPast ? .sun : .paper, isSmall: true) {
            withAnimation(.hop) { showsPast = isPast }
        }
        .accessibilityAddTraits(showsPast == isPast ? .isSelected : [])
    }

    @ViewBuilder
    private var currentList: some View {
        ForEach(requests) { request in
            Card {
                ForEach(request.bookIDs, id: \.self) { id in
                    BookRow(book: store.book(id)) {
                        if request.isApproved {
                            StatusText(t("Ready, come and get it", "Đã duyệt, tới lấy sách nhé"), .ok)
                        } else {
                            StatusText(t("Waiting for staff", "Chờ nhân viên duyệt"), .warn)
                        }
                    }
                }
                CrayonButton(t("Cancel request", "Hủy yêu cầu"), .paper, isSmall: true) { askToCancel(request) }
            }
            .rises(4)
        }
        ForEach(loans) { loan in
            Card {
                BookRow(book: store.book(loan.bookID), coverWidth: 66) {
                    SoftText(t("Due \(loan.dueDate.dayLabel)", "Hẹn trả \(loan.dueDate.dayLabel)"))
                    StatusText(loan.dueLabel, loan.isLate ? .bad : .ok)
                }
                SoftText(loan.isLate
                         ? t("Late books cannot be renewed. Please return it.",
                             "Sách trễ hạn không gia hạn được. Trả giúp nhé.")
                         : t("Need more time? Ask the staff before the due date.",
                             "Cần thêm thời gian? Nhờ nhân viên trước ngày hẹn trả."))
            }
            .rises(5)
        }
        if requests.isEmpty && loans.isEmpty {
            EmptyPage(drawing: "d-book", title: t("No books right now", "Chưa mượn cuốn nào"),
                      message: t("Pick something from the shelf.", "Chọn một cuốn trên kệ nhé."))
        }
    }

    private var pastList: some View {
        ForEach(past) { item in
            Card {
                BookRow(book: store.book(item.bookID)) { SoftText(item.label) }
            }
            .rises(4)
        }
    }

    private func askToCancel(_ request: LibraryRequest) {
        router.ask("d-letter", t("Cancel this request?", "Hủy yêu cầu này?"),
                   t("The books go back to the shelf.", "Sách sẽ trở về kệ."),
                   [DialogAction(title: t("Cancel request", "Hủy yêu cầu"), fill: .reject) {
                       withAnimation(.hop) { store.cancel(request) }
                   }, .cancel(t("Keep it", "Giữ lại"))])
    }
}

/// Thẻ thư viện: mã thật to để đọc cho nhân viên.
private struct IDCard: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        Card {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    SoftText(t("Your library ID", "Mã thư viện của bạn"))
                    Text(store.myID).font(LibraryFont.heavy(38)).tracking(3)
                        .lineLimit(1).minimumScaleFactor(0.4)
                    SoftText(t("Read it to the staff when you borrow or return.",
                               "Đọc mã này cho nhân viên khi mượn hoặc trả."))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Drawing(store.runningFee(of: store.myID) > 0 ? "kid-sad" : "kid-wave", 92, 96)
                    .sways(lift: 0, tilt: 1.5)
            }
        }
    }
}

/// Tiền phạt của tôi. Bấm Pay chỉ tạo khoản trả đang chờ, nợ giảm khi nhân viên xác nhận.
private struct MyFees: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let debt = store.settledDebt(of: store.myID)
        let running = store.runningFee(of: store.myID)

        if debt == 0 && running == 0 {
            Text(t("No unpaid fees", "Không nợ tiền phạt"))
                .font(LibraryFont.bold())
                .foregroundStyle(Palette.tone(.ok))
        } else {
            Card {
                Text(t("Due now · \(debt.vnd)", "Cần trả · \(debt.vnd)"))
                    .font(LibraryFont.title(20))
                    .foregroundStyle(Palette.tone(.bad))
                ForEach(store.openFines(of: store.myID)) { fine in
                    DashedLine()
                    FineLine(fine: fine)
                    if let payment = store.pendingPayment(for: fine) {
                        StatusText(t("\(payment.amount.vnd) is waiting for staff to confirm",
                                     "\(payment.amount.vnd) đang chờ nhân viên xác nhận"), .warn)
                    } else {
                        CrayonButton(t("Pay", "Trả tiền"), isSmall: true) {
                            router.show(.pay(fine))
                        }
                    }
                }
                if running > 0 {
                    DashedLine()
                    RunningFeeLine(amount: running)
                }
            }
        }
    }
}

/// Một khoản phạt đã chốt: tên sách, trễ mấy ngày, còn lại bao nhiêu.
struct FineLine: View {
    let fine: Fine
    @Environment(LibraryStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(store.book(fine.bookID).title).font(LibraryFont.title(16))
                if fine.kind == "OVERDUE" {
                    SoftText(t("Late by \(fine.daysLate) days, \(fine.closedOn.dayLabel)",
                               "Trễ \(fine.daysLate) ngày, \(fine.closedOn.dayLabel)"))
                } else {
                    SoftText((fine.kind == "DAMAGE" ? t("Damage", "Hư hỏng") : t("Lost", "Mất sách")) + " · " + fine.reason)
                }
            }
            Spacer(minLength: 0)
            Text(fine.remaining.vnd).font(LibraryFont.title(16))
        }
    }
}

struct RunningFeeLine: View {
    let amount: Int

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(t("Fees that are still running", "Phí đang tính, sách chưa trả")).font(LibraryFont.title(16))
                SoftText(t("The fee is added when the book comes back.", "Phí được chốt khi trả sách."))
            }
            Spacer(minLength: 0)
            Text(amount.vnd).font(LibraryFont.title(16))
        }
    }
}
