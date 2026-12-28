import SwiftUI

/// Sách đang ở ngoài: nhận trả, gia hạn, báo hỏng, báo mất.
struct StaffLoansView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var search = ""

    var body: some View {
        let loans = store.loansByDueDate.filter { store.person($0.personID).matches(search) }

        LibraryPage(title: t("Loans", "Đang mượn")) {
            PersonSearch(text: $search).rises(1)
            ForEach(Array(loans.enumerated()), id: \.element.id) { order, loan in
                LoanCard(loan: loan) { buttons(loan) }
                    .departs(loan.id)
                    .rises(order + 2)
            }
            if store.loans.isEmpty {
                EmptyPage(drawing: "d-book", title: t("Every book is home", "Sách đã về đủ"))
            } else if loans.isEmpty {
                NobodyMatches()
            }
        }
    }

    private func buttons(_ loan: Loan) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                CrayonButton(t("Return", "Nhận trả"), .approve, isSmall: true) { askReturn(loan) }
                CrayonButton(t("Renew", "Gia hạn"), .sky, isSmall: true) { askRenew(loan) }
                    .disabled(loan.isLate)      // sách trễ hạn không được gia hạn
            }
            HStack(spacing: 12) {
                CrayonButton(t("Damaged", "Hỏng"), .reject, isSmall: true) {
                    router.show(.damage(subject: details(loan)) { close(loan, as: .damaged, reason: $0) })
                }
                CrayonButton(t("Lost", "Đã mất"), .paper, isSmall: true) { askLost(loan) }
            }
        }
    }

    private func details(_ loan: Loan) -> String {
        var lines = [store.book(loan.bookID).title, loan.copyID]
        if loan.isLate {
            lines.append(t("Late fee \(store.fee(for: loan).vnd)", "Phí trễ \(store.fee(for: loan).vnd)"))
        }
        return lines.joined(separator: "\n")
    }

    private func close(_ loan: Loan, as ending: PastLoan.Ending, reason: String? = nil) {
        router.depart(loan.id) { store.close(loan, as: ending, reason: reason) }
    }

    private func askReturn(_ loan: Loan) {
        router.ask("d-book", t("Take this book back?", "Nhận lại cuốn này?"), details(loan),
                   [DialogAction(title: t("Yes, it is back", "Đã nhận sách"), fill: .approve) { close(loan, as: .returned) },
                    .cancel()])
    }

    private func askRenew(_ loan: Loan) {
        let day = store.newDueDate(for: loan).dayLabel
        router.ask("d-clock", t("Keep it a bit longer?", "Cho mượn thêm?"),
                   store.book(loan.bookID).title + "\n" + t("New due date: \(day)", "Hẹn trả mới: \(day)"),
                   [DialogAction(title: t("Renew", "Gia hạn"), fill: .sun) {
                       withAnimation(.hop) { store.renew(loan) }
                   }, .cancel()])
    }

    private func askLost(_ loan: Loan) {
        router.ask("d-cross", t("Is this book lost?", "Cuốn này bị mất?"), details(loan),
                   [DialogAction(title: t("Mark as lost", "Ghi là mất"), fill: .reject) { close(loan, as: .lost) },
                    .cancel()])
    }
}

/// Thẻ một cuốn đang được mượn, dùng cho cả staff và admin.
struct LoanCard<Extra: View>: View {
    let loan: Loan
    @ViewBuilder var extra: Extra
    @Environment(LibraryStore.self) private var store

    var body: some View {
        Card {
            PersonLine(person: store.person(loan.personID))
            BookRow(book: store.book(loan.bookID), coverWidth: 54) {
                SoftText(loan.copyID)
                if loan.isLate {
                    StatusText(loan.dueLabel, .bad)
                } else {
                    StatusText(t("Due \(loan.dueDate.dayLabel)", "Hẹn trả \(loan.dueDate.dayLabel)"), .ok)
                }
            }
            extra
        }
    }
}
