import SwiftUI

/// Từng cuốn trong kho, lọc theo trạng thái.
struct InventoryView: View {
    @Environment(LibraryStore.self) private var store
    @State private var filter: CopyStatus?          // nil = tất cả
    @State private var search = ""
    @State private var limit = 10
    @Environment(Router.self) private var router

    private var found: [LibraryCopy] {
        let word = search.trimmingCharacters(in: .whitespaces).lowercased()
        return store.copies.filter { copy in
            (filter == nil || copy.status == filter)
                && (word.isEmpty || "\(copy.id) \(store.book(copy.bookID).title)".lowercased().contains(word))
        }
    }

    var body: some View {
        let copies = found
        let options: [CopyStatus?] = [nil] + CopyStatus.allCases

        LibraryPage(title: t("Inventory", "Kho sách")) {
            if store.isConnected {
                CrayonButton(t("Report damage · 1–2 copies", "Báo hư · 1–2 cuốn"), .butter, isSmall: true) {
                    router.management = .damage(nil)
                }
                if !store.copiesToFix.isEmpty { MCRepairGroups() }
            }
            ChipRow(options: options, selection: $filter,
                    count: { status in status.map(store.count) ?? store.copies.count },
                    label: { status in status?.label ?? t("All", "Tất cả") })
                .padding(.vertical, -6)
                .rises(1)
            CrayonField(prompt: t("Copy ID or title", "Mã cuốn hoặc tên sách"), text: $search).rises(2)
            if copies.isEmpty {
                EmptyPage(drawing: "d-box", title: t("Nothing here", "Không có cuốn nào"))
            } else {
                CopyList(copies: Array(copies.prefix(limit))).rises(3)
                if copies.count > limit {
                    CrayonButton(t("Show \(copies.count - limit) more", "Xem thêm \(copies.count - limit) cuốn"),
                                 .paper, isSmall: true) { limit = copies.count }
                }
            }
        }
        .onChange(of: filter) { limit = 10 }
        .onChange(of: search) { limit = 10 }
    }
}

/// Danh sách cuốn sách có nút Move, dùng cho kho và trang "cần sửa" của admin.
struct CopyList: View {
    let copies: [LibraryCopy]
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        Card(spacing: 10) {
            ForEach(copies) { copy in
                HStack(spacing: 12) {
                    CoverView(book: store.book(copy.bookID), width: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(copy.id).font(LibraryFont.title(16))
                        StatusText(copy.status.label, copy.status.tone)
                    }
                    Spacer(minLength: 0)
                    Button { tapMove(copy) } label: {
                        Text(store.isConnected ? t("Details", "Chi tiết") : t("Move", "Chuyển"))
                            .font(LibraryFont.hand())
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .crayonBox(.sky)
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(t("Move \(copy.id)", "Chuyển \(copy.id)"))
                }
                if copy.id != copies.last?.id { DashedLine() }
            }
        }
    }

    /// Cuốn đang mượn hoặc đã mất chỉ hiện lời giải thích, các cuốn khác mới cần ghi lên server.
    private func tapMove(_ copy: LibraryCopy) {
        if copy.status == .borrowed || copy.status == .lost {
            askToMove(copy)
        } else {
            if store.isConnected { router.management = .copy(copy) }
            else { askToMove(copy) }
        }
    }

    private func askToMove(_ copy: LibraryCopy) {
        switch copy.status {
        case .borrowed:
            let holder = store.loan(ofCopy: copy.id).map { ", \(store.person($0.personID).name) \($0.personID)" } ?? ""
            router.ask("d-book", t("This copy is with a reader", "Cuốn này đang có người mượn"),
                       copy.id + holder + "\n" + t("To change it, use Return, Damaged or Lost in Loans.",
                                                   "Muốn đổi, dùng Nhận trả, Hỏng hoặc Mất ở mục Đang mượn."),
                       [DialogAction(title: "OK", fill: .sun)])
        case .lost:
            router.ask("d-book", t("This copy is lost", "Cuốn này đã mất"),
                       copy.id + "\n" + t("A lost copy keeps its record and cannot go back to the shelf.",
                                          "Cuốn đã mất được giữ hồ sơ, không đưa lại lên kệ."),
                       [DialogAction(title: "OK", fill: .sun)])
        default:
            let targets: [CopyStatus] = [.available, .damaged, .underRepair].filter { $0 != copy.status }
            router.ask("d-box", t("Move this copy to", "Chuyển cuốn này sang"),
                       copy.id + "\n" + store.book(copy.bookID).title,
                       targets.map { status in
                           DialogAction(title: status.label, fill: fill(status)) { move(copy, to: status) }
                       } + [.cancel()])
        }
    }

    private func fill(_ status: CopyStatus) -> CrayonFill {
        switch status {
        case .available: .approve
        case .damaged: .reject
        default: .butter
        }
    }

    private func move(_ copy: LibraryCopy, to status: CopyStatus) {
        let finish = {
            withAnimation(.hop) { store.move(copy, to: status) }
            router.say(t("Moved to \(status.label)", "Đã chuyển sang \(status.label)"))
        }
        if status == .damaged {
            router.show(.damage(subject: copy.id, save: { _ in finish() }))     // báo hỏng phải có lý do
        } else {
            finish()
        }
    }
}
