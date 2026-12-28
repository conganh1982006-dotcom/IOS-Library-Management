import SwiftUI

/// Yêu cầu mượn đang chờ duyệt, và các khoản trả tiền đang chờ xác nhận.
struct RequestsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var search = ""

    var body: some View {
        let payments = store.paymentsToConfirm.filter { store.person($0.personID).matches(search) }
        let requests = store.newRequests.filter { store.person($0.personID).matches(search) }

        LibraryPage(title: t("Requests", "Yêu cầu")) {
            PersonSearch(text: $search).rises(1)
            ForEach(payments) { payment in
                PaymentCard(payment: payment).rises(2)
            }
            ForEach(Array(requests.enumerated()), id: \.element.id) { order, request in
                RequestToAnswer(request: request).rises(order + 2)
            }
            if store.newRequests.isEmpty && store.paymentsToConfirm.isEmpty {
                EmptyPage(drawing: "d-sun", title: t("No requests waiting", "Không có yêu cầu nào"),
                          message: t("New ones will show up here.", "Yêu cầu mới sẽ hiện ở đây."))
            } else if payments.isEmpty && requests.isEmpty {
                NobodyMatches()
            }
        }
    }
}

/// Yêu cầu kèm nút Duyệt và Từ chối. Staff và Admin dùng chung.
struct RequestToAnswer: View {
    let request: LibraryRequest
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        RequestCard(request: request) {
            HStack(spacing: 12) {
                CrayonButton(t("Approve", "Duyệt"), .approve, isSmall: true) { approve() }
                CrayonButton(t("Reject", "Từ chối"), .reject, isSmall: true) { router.show(.reject(request)) }
            }
        }
        .departs(request.id)
    }

    private func approve() {
        let name = store.person(request.personID).name
        let isAdmin = store.me?.role == .admin
        router.depart(request.id, stamp: "d-check") {
            store.approve(request)
            router.say(isAdmin
                ? t("Approved. Staff will hand over to \(name)", "Đã duyệt. Nhân viên sẽ giao sách cho \(name)")
                : t("\(name) moved to Hand over", "\(name) đã sang Giao sách"))
        }
    }
}

/// Thẻ yêu cầu: người mượn, ngày yêu cầu, số sách, nợ, danh sách sách và phần nút.
struct RequestCard<Actions: View>: View {
    let request: LibraryRequest
    @ViewBuilder var actions: Actions
    @Environment(LibraryStore.self) private var store

    var body: some View {
        let debt = store.debt(of: request.personID)
        Card {
            PersonLine(person: store.person(request.personID))
            HStack(alignment: .top) {
                Fact(label: t("Asked", "Ngày yêu cầu"), value: request.askedOn.dayLabel)
                Spacer()
                Fact(label: t("Books", "Sách"), value: "\(request.bookIDs.count)")
                Spacer()
                Fact(label: t("Debt", "Nợ"), value: debt > 0 ? debt.vnd : t("No debt", "Không nợ"), tone: debt > 0 ? .bad : .ok)
            }
            RequestBooks(request: request)
            actions
        }
    }
}

/// Xác nhận đã nhận tiền. Người tạo khoản trả không thấy nút xác nhận của chính mình.
struct PaymentCard: View {
    let payment: Payment
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let person = store.person(payment.personID)
        Card {
            PersonLine(person: person)
            Text(t("Paying \(payment.amount.vnd)", "Trả \(payment.amount.vnd)")).font(LibraryFont.title(19))
            if let fine = store.fine(of: payment) {
                SoftText(t("Late fee: \(store.book(fine.bookID).title)", "Phí trễ: \(store.book(fine.bookID).title)"))
            }
            if store.canConfirm(payment) {
                HStack(spacing: 12) {
                    CrayonButton(t("Money received", "Đã nhận tiền"), .approve, isSmall: true) {
                        store.whenReady { receive(person) }
                    }
                    CrayonButton(t("Not received", "Chưa nhận"), .reject, isSmall: true) {
                        store.whenReady { router.depart(payment.id) { store.drop(payment) } }
                    }
                }
            } else {
                StatusText(t("Another staff member has to confirm this.", "Cần một nhân viên khác xác nhận."), .warn)
            }
        }
        .departs(payment.id)
    }

    private func receive(_ person: Person) {
        router.depart(payment.id, stamp: "d-check") {
            store.confirm(payment)
            router.say(t("\(payment.amount.vnd) paid by \(person.name)", "\(person.name) đã trả \(payment.amount.vnd)"))
        }
    }
}
