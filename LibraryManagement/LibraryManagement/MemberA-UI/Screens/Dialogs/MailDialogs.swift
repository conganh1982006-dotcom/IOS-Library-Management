import SwiftUI

/// Lý do từ chối. Chọn lý do nào thì thư được viết sẵn theo lý do đó, vẫn sửa được.
enum RejectReason: String, CaseIterable, Identifiable {
    case debt, noCopy, hasTwoBooks, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .debt: t("Unpaid fees", "Còn nợ phí")
        case .noCopy: t("No copy left", "Hết sách")
        case .hasTwoBooks: t("Has 2 books", "Đã mượn đủ 2")
        case .other: t("Other", "Khác")
        }
    }
}

private extension Person {
    var address: String { email.isEmpty ? name : email }
}

/// Viết sẵn nội dung mail cho người mượn.
enum MailText {
    static func rejection(_ reason: RejectReason?, to person: Person, books: String, debt: Int) -> String {
        let body: String
        switch reason {
        case .debt:
            body = t("We could not approve your request for \"\(books)\" because you still owe \(debt.vnd). Please pay the fee, then send the request again.",
                     "Thư viện chưa thể duyệt yêu cầu mượn \"\(books)\" vì bạn còn nợ \(debt.vnd). Bạn trả phí rồi gửi lại yêu cầu nhé.")
        case .noCopy:
            body = t("There is no copy of \"\(books)\" left right now. Please try again later.",
                     "\"\(books)\" hiện đã hết sách. Bạn thử lại sau nhé.")
        case .hasTwoBooks:
            body = t("Each reader can have \(LibraryRules.maxBooks) books at a time. Please return one, then send the request again.",
                     "Mỗi người mượn tối đa \(LibraryRules.maxBooks) cuốn. Bạn trả bớt sách rồi gửi lại yêu cầu nhé.")
        case .other, nil:
            return greeting(person)
        }
        return greeting(person) + body + goodbye
    }

    static func reminder(to person: Person, fee: Int) -> String {
        greeting(person)
            + t("You have a book past its due date. The late fee is \(fee.vnd) so far and grows every day. Please bring the book back soon.",
                "Bạn có sách đã quá hạn trả. Phí trễ hiện là \(fee.vnd) và còn tăng mỗi ngày. Bạn mang sách tới trả sớm nhé.")
            + goodbye
    }

    private static func greeting(_ person: Person) -> String { t("Hi \(person.name),\n\n", "Chào \(person.name),\n\n") }
    private static var goodbye: String { t("\n\nThe library", "\n\nThư viện") }
}

/// Phần chung của hai hộp thoại viết mail: người nhận, nội dung, nút gửi.
private struct MailForm: View {
    let person: Person
    @Binding var text: String
    let sendTitle: String
    let sendFill: CrayonFill
    let send: () -> Void
    @Environment(Router.self) private var router

    var body: some View {
        CrayonField(prompt: t("Message", "Nội dung"), text: $text, kind: .long(6...12))
            .multilineTextAlignment(.leading)
            .padding(.bottom, 4)
        CrayonButton(sendTitle, sendFill) {
            router.dialog = nil
            send()
            router.say(t("Sent to \(person.name)", "Đã gửi tới \(person.name)"))
        }
        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).count < 30
                  || text.unicodeScalars.count > 500)      // Rules chỉ nhận lý do tối đa 500 ký tự
        CrayonButton(t("Cancel", "Hủy"), .paper) { router.dialog = nil }
    }
}

struct RejectDialog: View {
    let request: LibraryRequest
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var reason: RejectReason?
    @State private var text = ""

    var body: some View {
        let person = store.person(request.personID)

        DialogCard(title: t("Write to the borrower", "Gửi mail cho người mượn"),
                   message: t("To \(person.address)", "Tới \(person.address)")) {
            ChoiceGrid(options: RejectReason.allCases, selection: $reason) { $0.label }
                .padding(.bottom, 6)
            MailForm(person: person, text: $text,
                     sendTitle: t("Send email and reject", "Gửi mail và từ chối"), sendFill: .reject) {
                let letter = text
                router.depart(request.id, stamp: "d-letter") { store.reject(request, mail: letter) }
            }
        }
        .onAppear {
            // Người đang nợ thì chọn sẵn lý do "còn nợ phí".
            if store.debt(of: person.id) > 0 { reason = .debt }
            fillIn(person)
        }
        .onChange(of: reason) { fillIn(person) }
    }

    private func fillIn(_ person: Person) {
        text = MailText.rejection(reason, to: person,
                                  books: request.bookIDs.map { store.book($0).title }.joined(separator: ", "),
                                  debt: store.debt(of: person.id))
    }
}

struct RemindDialog: View {
    let person: Person
    @Environment(LibraryStore.self) private var store
    @State private var text = ""

    var body: some View {
        DialogCard(title: t("Write to the borrower", "Gửi mail cho người mượn"),
                   message: t("To \(person.address)", "Tới \(person.address)")) {
            MailForm(person: person, text: $text, sendTitle: t("Send email", "Gửi mail"), sendFill: .sun) {
                store.remind(person.id, text)
            }
        }
        .onAppear { text = MailText.reminder(to: person, fee: store.runningFee(of: person.id)) }
    }
}
