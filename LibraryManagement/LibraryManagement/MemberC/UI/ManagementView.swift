import SwiftUI
import Foundation

enum MCPanel: Identifiable {
    case damage(LibraryCopy?), copy(LibraryCopy), waive(Fine), people, charges, inventory, history

    var id: String {
        switch self {
        case .damage(let c): "report-" + (c?.id ?? "")
        case .copy(let c): "copy-" + c.id
        case .waive(let f): "waive-" + f.id
        case .people: "people"
        case .charges: "charges"
        case .inventory: "inventory"
        case .history: "history"
        }
    }
}

struct MCOperations: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        Card {
            Text(t("Library desk", "Nghiệp vụ thư viện")).font(LibraryFont.title(18))
            CrayonButton(t("Reader cards", "Thẻ bạn đọc"), .sky, isSmall: true) { router.management = .people }
            CrayonButton(t("Loss & damage fees", "Phí mất và hư hỏng"), .butter, isSmall: true) { router.management = .charges }
            CrayonButton(t("Copies & repairs", "Bản sao và sửa chữa"), .leaf, isSmall: true) { router.management = .inventory }
            CrayonButton(t("Repair history", "Lịch sử xử lý"), .paper, isSmall: true) { router.management = .history }
            if store.me?.role == .admin {
                DashedLine()
                Fact(label: t("Collected", "Đã thu"), value: store.fines.reduce(0) { $0 + $1.paid }.vnd)
                Fact(label: t("Outstanding", "Còn phải thu"), value: store.fines.reduce(0) { $0 + $1.remaining }.vnd)
                Fact(label: t("Pending payments", "Chờ xác nhận"), value: String(store.payments.count))
            }
        }
    }
}

struct MCManagementView: View {
    let panel: MCPanel
    @Environment(Router.self) private var router
    @Environment(LibraryStore.self) private var store

    var body: some View {
        NavigationStack {
            Group {
                switch panel {
                case .damage(let copy): MCDamageForm(first: copy)
                case .copy(let copy): MCCopyPage(copy: copy)
                case .waive(let fine): MCFeeForm(fine: fine, loan: nil, report: nil)
                case .people: MCReaderList()
                case .charges: MCChargeList()
                case .inventory: MCCopyList()
                case .history: MCIssueHistory()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("Close", "Đóng")) { router.management = nil }
                }
            }
        }
    }
}

/// Đóng sheet trước khi chạy để hộp thoại lỗi và nút thử lại của RootView luôn hiện.
struct MCSaveButton: View {
    let title: String
    let command: MemberCCommand?
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        Button(title) {
            guard let command else { return }
            router.management = nil
            store.commit(command) { router.say(t("Saved", "Đã lưu")) }
        }
        .disabled(command == nil || store.saving)
    }
}

private struct MCReaderList: View {
    @Environment(LibraryStore.self) private var store
    @State private var search = ""
    var body: some View {
        List {
            NavigationLink { MCReaderForm(person: nil) } label: {
                Label(t("New desk card", "Thêm thẻ tại quầy"), systemImage: "person.badge.plus")
            }
            ForEach(store.people.filter { $0.matches(search) }) { person in
                NavigationLink { MCReaderForm(person: person) } label: {
                    VStack(alignment: .leading) {
                        Text(person.name)
                        Text(person.id).font(.caption).foregroundStyle(.secondary)
                        if !person.cardActive { Text(t("Inactive", "Đã khóa thẻ")).foregroundStyle(.orange) }
                    }
                }
            }
        }
        .navigationTitle(t("Reader cards", "Thẻ bạn đọc"))
        .searchable(text: $search, prompt: t("Name, phone or ID", "Tên, điện thoại hoặc mã"))
    }
}

private struct MCReaderForm: View {
    let person: Person?
    @State private var name = ""
    @State private var phone = ""
    @State private var active = true
    var body: some View {
        Form {
            Section {
                if let person { Text(person.id).textSelection(.enabled) }
                TextField(t("Full name", "Họ tên"), text: $name)
                TextField(t("Phone (optional)", "Điện thoại (tùy chọn)"), text: $phone).keyboardType(.phonePad)
                if person != nil { Toggle(t("Card active", "Cho phép mượn"), isOn: $active) }
            } footer: {
                Text(t("A desk card does not create or change a login. Readers with email should sign up in the app.",
                       "Thẻ tại quầy không tạo hay đổi tài khoản. Bạn đọc dùng email nên tự đăng ký trong app."))
            }
            MCSaveButton(title: t("Save card", "Lưu thẻ"), command: Validators.optional(name) == nil ? nil :
                .card(id: person?.id, name: name, phone: phone, active: active))
        }
        .onAppear {
            name = person?.name ?? ""
            phone = person?.phone ?? ""
            active = person?.cardActive ?? true
        }
        .navigationTitle(t("Reader card", "Thẻ bạn đọc"))
    }
}

private struct MCChargeList: View {
    @Environment(LibraryStore.self) private var store
    @State private var search = ""
    private var eligible: [PastLoan] {
        store.past.filter {
            $0.ending != .returned && (store.person($0.personID).matches(search) ||
                $0.copyID.localizedCaseInsensitiveContains(search))
        }
    }
    var body: some View {
        List {
            if eligible.isEmpty { Text(t("No matching returns", "Không có lượt trả phù hợp")) }
            ForEach(eligible) { loan in
                let issue = store.reports.first { $0.loanItemId == loan.id }
                let key = loan.ending == .lost ? loan.id + "_lost" : (issue?.id ?? "") + "_damage"
                VStack(alignment: .leading, spacing: 5) {
                    Text(store.book(loan.bookID).title).font(.headline)
                    Text(store.person(loan.personID).name + " · " + loan.copyID)
                    Text(loan.label).font(.caption)
                    if let issue { Text(issue.reason) }
                    if let fine = store.fines.first(where: { $0.id == key }) {
                        Text(t("Assessed", "Đã lập phí") + " · " + fine.amount.vnd).foregroundStyle(.secondary)
                    } else if loan.ending == .lost || issue != nil {
                        NavigationLink(t("Assess fee", "Lập phí bồi thường")) {
                            MCFeeForm(fine: nil, loan: loan, report: loan.ending == .lost ? nil : issue)
                        }
                    }
                }
            }
        }
        .navigationTitle(t("Loss & damage", "Mất và hư hỏng"))
        .searchable(text: $search, prompt: t("Reader or copy", "Bạn đọc hoặc mã cuốn"))
    }
}

private struct MCFeeForm: View {
    let fine: Fine?
    let loan: PastLoan?
    let report: DamageReport?
    @State private var amount = ""
    @State private var reason = ""
    @Environment(LibraryStore.self) private var store

    private var command: MemberCCommand? {
        guard let n = Int64(amount), (1...1_000_000_000_000).contains(n),
              Validators.optional(reason) != nil else { return nil }
        if let fine {
            guard n <= Int64(fine.remaining), store.pendingPayment(for: fine) == nil else { return nil }
            return .waive(fine: fine.id, amount: n, reason: reason)
        }
        guard let loan else { return nil }
        return .assess(item: loan.id, report: report?.id, amount: n, reason: reason)
    }

    var body: some View {
        Form {
            if let fine {
                Text(store.person(fine.personID).name)
                Text(store.book(fine.bookID).title)
                LabeledContent(t("Outstanding", "Còn nợ"), value: fine.remaining.vnd)
            }
            if let loan {
                Text(store.person(loan.personID).name)
                Text(loan.copyID + " · " + loan.label)
            }
            TextField(t("Amount in VND", "Số tiền (VND)"), text: $amount).keyboardType(.numberPad)
            TextField(t("Reason", "Lý do"), text: $reason, axis: .vertical).lineLimit(2...5)
            MCSaveButton(title: t("Confirm", "Xác nhận"), command: command)
        }
        .navigationTitle(fine == nil ? t("Assess fee", "Lập phí") : t("Waive fee", "Miễn giảm"))
        .onAppear { if let fine { amount = String(fine.remaining) } }
    }
}
