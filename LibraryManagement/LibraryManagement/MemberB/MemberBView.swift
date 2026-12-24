import SwiftUI

// Demo only. The final screens can call BorrowingModel directly.
@MainActor
struct MemberBView: View {
    @State private var model: BorrowingModel
    @State private var page = 0
    @State private var search = ""
    @State private var category: String?
    @State private var author: String?
    @State private var onlyAvailable = false
    @State private var selectedBook: BookDetail?
    @State private var borrowerInput = ""
    @State private var scanText = ""
    @State private var reason = ""
    @State private var pair: [String] = []
    @State private var confirmation: LoanAction?
    @State private var prompt = ""
    @State private var showConfirm = false
    let logout: () -> Void

    init(uid: String, logout: @escaping () -> Void) {
        _model = State(initialValue: BorrowingModel(uid: uid))
        self.logout = logout
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Chức năng", selection: $page) {
                        Text("Sách").tag(0)
                        Text("Giỏ (\(model.cart.bookIDs.count))").tag(1)
                        Text("Yêu cầu").tag(2)
                        Text("Lịch sử").tag(3)
                    }.pickerStyle(.segmented)
                    if model.busy { ProgressView("Đang xử lý…") }
                    if !model.message.isEmpty { Text(model.message).font(.footnote).textSelection(.enabled) }
                    if let cmd = model.pending, !model.busy {
                        Text("Chưa xác nhận thành công. Đối chiếu trước khi bỏ lệnh " + cmd.id)
                        Button("Thử lại cùng mã") { Task { await model.retry() } }
                        Button("Đã đối chiếu, bỏ lệnh", role: .destructive) { model.discardAfterReview() }
                    }
                }
                if model.staff && page != 0 { staffFields }
                if page == 0 { catalog }
                if page == 1 { cart }
                if page == 2 { requests }
                if page == 3 { history }
            }
            .disabled(model.busy)
            .navigationTitle(model.profile?.role ?? "Thư viện")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đăng xuất", action: logout).disabled(model.busy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Tải lại") {
                        pair = []
                        Task { await model.refresh() }
                    }.disabled(model.busy)
                }
            }
            .task { await model.refresh() }
            .sheet(item: $selectedBook) { row in detail(row) }
            .alert("Ghi vào Firestore của nhóm?", isPresented: $showConfirm) {
                Button("Hủy", role: .cancel) {}
                Button("Xác nhận") {
                    if let action = confirmation {
                        Task {
                            await model.perform(action)
                            if model.pending == nil {
                                scanText = ""
                                reason = ""
                                pair = []
                            }
                        }
                    }
                }
            } message: {
                Text(prompt)
            }
        }
    }
    private func confirm(_ action: LoanAction, _ label: String) {
        confirmation = action
        prompt = label
        showConfirm = true
    }

    private var staffFields: some View {
        Section("Thủ thư") {
            if page != 2 {
                TextField("Borrower ID (khác UID)", text: $borrowerInput)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Chọn độc giả") {
                    pair = []
                    Task {
                        await model.refresh(
                            for: borrowerInput.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
                Text("Đang chọn: " + (model.borrower.isEmpty ? "Chưa chọn" : model.borrower))
            }
            if page == 1 || page == 2 {
                TextField("Copy ID theo thứ tự, cách bằng dấu phẩy", text: $scanText)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if page != 1 {
                TextField(page == 2 ? "Lý do từ chối" : "Mô tả hư hỏng", text: $reason)
            }
        }
    }

    @ViewBuilder private var catalog: some View {
        Section {
            TextField("Tên sách, tác giả, ISBN, mã sách", text: $search).autocorrectionDisabled()
            Picker("Thể loại", selection: $category) {
                Text("Tất cả").tag(nil as String?)
                ForEach(model.catalog.categories) { Text($0.name).tag(Optional($0.id)) }
            }
            Picker("Tác giả", selection: $author) {
                Text("Tất cả").tag(nil as String?)
                ForEach(model.catalog.authors) { Text($0.name).tag(Optional($0.id)) }
            }
            Toggle("Chỉ còn sách", isOn: $onlyAvailable)
        }
        Section {
            let results = model.catalog.search(
                search, author: author, category: category, availableOnly: onlyAvailable)
            if results.isEmpty && !model.busy { Text("Không có kết quả") }
            ForEach(results) { row in
                Button {
                    selectedBook = row
                } label: {
                    VStack(alignment: .leading) {
                        Text(row.book.title).font(.headline)
                        Text(row.authorNames + " · Còn \(row.availableCount)").font(.subheadline)
                    }
                }
            }
        }
    }

    private func detail(_ row: BookDetail) -> some View {
        NavigationStack {
            List {
                Section {
                    Text(row.book.title).font(.headline)
                    Text(row.authorNames)
                    Text(row.category?.name ?? "Chưa phân loại")
                    Text(row.book.synopsis ?? "Tóm tắt chưa cập nhật")
                    Text("Số trang: " + (row.book.pageCount.map { String($0) } ?? "Chưa cập nhật"))
                    if let publisher = row.book.publisher { Text(publisher) }
                    if let year = row.book.publicationYear { Text("Năm xuất bản: \(year)") }
                    if let isbn = row.book.isbn { Text("ISBN: " + isbn) }
                    Button("Thêm vào giỏ") {
                        model.add(row)
                        selectedBook = nil
                    }.disabled(
                        model.cart.bookIDs.count >= 2 || model.cart.quantity(row.id) >= row.availableCount)
                }
                Section("Còn \(row.availableCount) cuốn") {
                    ForEach(row.copies) { copy in
                        Text(copy.id + " " + (copy.shelfLocation ?? "")).textSelection(.enabled)
                    }
                }
            }.toolbar { Button("Đóng") { selectedBook = nil } }
        }
    }

    private func checkout(_ b: String, _ books: [String], _ request: String?) -> some View {
        let copies = scanText.split(separator: ",").map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return Button("Bàn giao cho " + b) {
            confirm(
                .checkout(borrower: b, books: books, copies: copies, request: request),
                "Bàn giao \(copies.joined(separator:", ")) cho \(b)")
        }.disabled(b.isEmpty || copies.count != books.count || model.pending != nil)
    }

    private var cart: some View {
        Section("Tối đa 2 cuốn") {
            let ids = model.cart.bookIDs
            if ids.isEmpty { Text("Giỏ trống") }
            ForEach(Array(ids.enumerated()), id: \.offset) { entry in
                Button("Bỏ · " + (model.catalog.detail(entry.element)?.book.title ?? entry.element)) {
                    model.remove(entry.element)
                }
            }
            if !ids.isEmpty {
                Button("Gửi yêu cầu") {
                    confirm(
                        .submit(borrower: model.borrower, books: ids),
                        "Gửi yêu cầu cho \(model.borrower) · \(ids.joined(separator:", "))")
                }.disabled(model.borrower.isEmpty || model.pending != nil)
                if model.staff { checkout(model.borrower, ids, nil) }
            }
        }
    }

    @ViewBuilder private var requests: some View {
        if model.queue.isEmpty { Text("Chưa có yêu cầu") }
        ForEach(model.queue) { r in
            Section(r.borrowerId + " · " + r.status) {
                Text(r.bookIds.joined(separator: " → "))
                Text(r.id).font(.caption).textSelection(.enabled)
                if let note = r.rejectionReason { Text(note) }
                if model.staff && r.status == "PENDING" {
                    decision(r, .approve, "Duyệt")
                    decision(r, .reject, "Từ chối")
                }
                if ["PENDING", "APPROVED"].contains(r.status) { decision(r, .cancel, "Hủy yêu cầu") }
                if model.staff && r.status == "APPROVED" { checkout(r.borrowerId, r.bookIds, r.id) }
            }
        }.disabled(model.pending != nil)
    }

    private func decision(_ r: BorrowRequest, _ decision: RequestDecision, _ label: String) -> some View {
        Button(label) {
            let note = decision == .reject && !reason.isEmpty ? reason : nil
            confirm(.decide(request: r.id, decision: decision, reason: note), label + " · " + r.id)
        }
    }

    @ViewBuilder private var history: some View {
        if let h = model.history {
            Section("Tổng hợp · " + model.borrower) {
                Text("Đang mượn \(h.active.count) · Trễ \(h.overdueCount)")
                Text("Nợ đã lập: \(h.outstandingVnd) đ")
                Text("Trễ tạm tính: \(h.estimatedOverdueVnd) đ")
                if model.staff && pair.count == 2 {
                    Button("Trả 2 cuốn đã chọn") {
                        confirm(.close(items: pair, mode: .clean, reason: nil), "Trả hai cuốn lành, đúng hạn")
                    }.disabled(model.pending != nil)
                }
            }
            ForEach(h.active + h.closed) { i in
                Section(i.copyId + " · " + i.state) {
                    Text(model.catalog.detail(i.bookId)?.book.title ?? i.bookId)
                    if let t = h.tickets[i.ticketId] { Text("Mượn " + LibraryDay.label(t.issuedDay)) }
                    Text("Hạn " + LibraryDay.label(i.dueDay) + " · Gia hạn \(i.renewals) lần")
                    if let day = i.closedDay { Text((i.closeMode ?? "") + " · " + LibraryDay.label(day)) }
                    if model.staff && i.state == "ACTIVE" { controls(i, h.today) }
                }
            }
        } else if model.staff {
            Text("Chọn độc giả để xem lịch sử.")
        }
    }

    private func controls(_ item: LoanItem, _ today: Int64) -> some View {
        Group {
            if today <= item.dueDay {
                Button("Gia hạn") {
                    confirm(.renew(item: item.id, expectedDue: item.dueDay), "Gia hạn " + item.copyId)
                }
                Button(pair.contains(item.id) ? "Bỏ chọn" : "Chọn trả gộp") {
                    if pair.contains(item.id) {
                        pair.removeAll { $0 == item.id }
                    } else if pair.count < 2 {
                        pair.append(item.id)
                    }
                }
            }
            Button("Trả lành") {
                confirm(.close(items: [item.id], mode: .clean, reason: nil), "Trả " + item.copyId)
            }
            Button("Trả hỏng") {
                confirm(
                    .close(items: [item.id], mode: .damaged, reason: reason), item.copyId + " · " + reason)
            }.disabled(reason.isEmpty)
            Button("Ghi mất", role: .destructive) {
                confirm(.close(items: [item.id], mode: .lost, reason: nil), "Ghi mất " + item.copyId)
            }
        }.disabled(model.pending != nil)
    }
}
