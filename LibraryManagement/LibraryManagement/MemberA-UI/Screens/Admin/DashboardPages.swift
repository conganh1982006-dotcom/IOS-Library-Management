import SwiftUI

struct AllCopiesPage: View {
    let back: () -> Void
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        LibraryPage(title: t("All copies", "Tất cả cuốn sách"), back: back) {
            Card(spacing: 10) {
                ForEach(CopyStatus.allCases) { status in
                    HStack {
                        Text(status.label).font(LibraryFont.bold())
                        Spacer()
                        Text("\(store.count(status))").font(LibraryFont.title(16))
                    }
                    if status != CopyStatus.allCases.last { DashedLine() }
                }
            }
            .rises(1)
            Card {
                ForEach(store.books) { book in
                    let free = store.freeCopies(of: book.id).count, all = store.copies(of: book.id).count
                    BookRow(book: book, coverWidth: 36) {
                        SoftText(t("\(free) of \(all) on the shelf", "\(free)/\(all) cuốn trên kệ"))
                    }
                }
            }
            .rises(2)
            CrayonButton(t("Open the book list", "Mở danh sách sách")) { router.go(to: 1) }.rises(3)
        }
    }
}

struct OnLoanPage: View {
    let back: () -> Void
    @Environment(LibraryStore.self) private var store
    @State private var search = ""

    var body: some View {
        let loans = store.loansByDueDate.filter { store.person($0.personID).matches(search) }

        LibraryPage(title: t("On loan", "Đang mượn"), back: back) {
            PersonSearch(text: $search).rises(1)
            ForEach(Array(loans.enumerated()), id: \.element.id) { order, loan in
                let debt = store.debt(of: loan.personID)
                LoanCard(loan: loan) {
                    if debt > 0 { StatusText(t("Debt \(debt.vnd)", "Nợ \(debt.vnd)"), .bad) }
                }
                .rises(order + 2)
            }
            if store.loans.isEmpty {
                EmptyPage(drawing: "d-book", title: t("Every book is home", "Sách đã về đủ"))
            } else if loans.isEmpty {
                NobodyMatches()
            }
        }
    }
}

struct OverduePage: View {
    let back: () -> Void
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var search = ""

    var body: some View {
        let loans = store.lateLoans.filter { store.person($0.personID).matches(search) }

        LibraryPage(title: t("Overdue", "Trễ hạn"), back: back) {
            PersonSearch(text: $search).rises(1)
            ForEach(Array(loans.enumerated()), id: \.element.id) { order, loan in
                LoanCard(loan: loan) {
                    Fact(label: t("Late fee so far", "Phí trễ tạm tính"), value: store.fee(for: loan).vnd, tone: .bad)
                    if store.isConnected {
                        ShareLink(item: MailText.reminder(to: store.person(loan.personID), fee: store.fee(for: loan))) {
                            Label(t("Share reminder", "Chia sẻ lời nhắc"), systemImage: "square.and.arrow.up")
                        }.foregroundStyle(Palette.ink)
                    } else {
                        CrayonButton(t("Send a reminder", "Gửi mail nhắc"), .sky, isSmall: true) {
                            router.show(.remind(store.person(loan.personID)))
                        }
                    }
                }
                .rises(order + 2)
            }
            if store.lateLoans.isEmpty {
                EmptyPage(drawing: "d-sun", title: t("Nobody is late", "Không ai trễ hạn"))
            } else if loans.isEmpty {
                NobodyMatches()
            }
        }
    }
}

/// Ai đang nợ. "Mark as paid" chỉ tạo khoản trả, một nhân viên khác phải xác nhận.
struct DebtsPage: View {
    let back: () -> Void
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var search = ""

    var body: some View {
        let people = store.peopleWithDebt.filter { $0.matches(search) }

        LibraryPage(title: t("Unpaid fees", "Còn nợ phí"), back: back) {
            PersonSearch(text: $search).rises(1)
            ForEach(Array(people.enumerated()), id: \.element.id) { order, person in
                card(person).departs(person.id).rises(order + 2)
            }
            if store.peopleWithDebt.isEmpty {
                EmptyPage(drawing: "d-sun", title: t("Nobody owes money", "Không ai nợ tiền"))
            } else if people.isEmpty {
                NobodyMatches()
            }
        }
    }

    private func card(_ person: Person) -> some View {
        let fines = store.openFines(of: person.id)
        let running = store.runningFee(of: person.id)

        return Card {
            PersonLine(person: person, amount: store.settledDebt(of: person.id))
            ForEach(fines) { fine in
                DashedLine()
                FineLine(fine: fine)
                if let payment = store.pendingPayment(for: fine) {
                    pending(payment)
                } else {
                    CrayonButton(t("Mark as paid", "Đã trả tiền"), .approve, isSmall: true) {
                        askPaid(fine, person)
                    }
                    if store.isConnected {
                        CrayonButton(t("Waive fee", "Miễn giảm"), .paper, isSmall: true) {
                            router.management = .waive(fine)
                        }
                    }
                }
            }
            if running > 0 {
                DashedLine()
                RunningFeeLine(amount: running)
            }
            if !store.isConnected && !fines.isEmpty {
                CrayonButton(t("Clear debt", "Xóa nợ"), .reject, isSmall: true) {
                    router.show(.clearDebt(person))
                }
            }
        }
    }

    @ViewBuilder
    private func pending(_ payment: Payment) -> some View {
        if store.canConfirm(payment) {
            CrayonButton(t("Confirm \(payment.amount.vnd)", "Xác nhận đã nhận \(payment.amount.vnd)"), .approve, isSmall: true) {
                store.confirm(payment) {
                    router.say(t("Payment confirmed", "Đã xác nhận trả tiền"))
                }
            }
        } else {
            StatusText(t("Waiting for another staff member to confirm \(payment.amount.vnd)",
                         "Chờ nhân viên khác xác nhận \(payment.amount.vnd)"), .warn)
        }
    }

    private func askPaid(_ fine: Fine, _ person: Person) {
        router.ask("d-check", t("Did they pay?", "Đã nhận tiền?"),
                   "\(person.name), \(fine.remaining.vnd)\n"
                    + t("Another staff member will confirm it.", "Một nhân viên khác sẽ xác nhận."),
                   [DialogAction(title: t("Yes, paid", "Đã nhận"), fill: .approve) {
                       withAnimation(.hop) { store.startPayment(for: fine, amount: fine.remaining) }
                   }, .cancel()])
    }
}

struct RepairsPage: View {
    let back: () -> Void
    @Environment(LibraryStore.self) private var store

    var body: some View {
        LibraryPage(title: t("To fix", "Cần sửa"), back: back) {
            if store.copiesToFix.isEmpty {
                EmptyPage(drawing: "d-sun", title: t("Nothing here", "Không có cuốn nào"))
            } else {
                MCRepairGroups().rises(1)
            }
        }
    }
}

struct WaitingPage: View {
    let back: () -> Void
    @Environment(LibraryStore.self) private var store
    @State private var search = ""

    var body: some View {
        let requests = store.newRequests.filter { store.person($0.personID).matches(search) }

        LibraryPage(title: t("Requests", "Yêu cầu"), back: back) {
            PersonSearch(text: $search).rises(1)
            if store.newRequests.isEmpty {
                EmptyPage(drawing: "d-sun", title: t("No requests waiting", "Không có yêu cầu nào"),
                          message: t("New ones will show up here.", "Yêu cầu mới sẽ hiện ở đây."))
            } else if requests.isEmpty {
                NobodyMatches()
            } else {
                ForEach(Array(requests.enumerated()), id: \.element.id) { order, request in
                    RequestToAnswer(request: request).rises(order + 2)
                }
            }
        }
    }
}
