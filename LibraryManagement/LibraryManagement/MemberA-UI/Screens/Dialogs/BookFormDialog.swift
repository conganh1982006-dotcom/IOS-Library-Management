import SwiftUI

/// Thêm sách mới hoặc sửa sách. Sách mới được chọn màu bìa và hình trên bìa.
struct BookFormDialog: View {
    let book: LibraryBook?
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var title: String
    @State private var author: String
    @State private var category: String
    @State private var copies: String
    @State private var summary: String
    @State private var cloth = ClothColor.blue
    @State private var emblem = Emblem.moon

    init(book: LibraryBook?) {
        self.book = book
        _title = State(initialValue: book?.title ?? "")
        _author = State(initialValue: book?.author ?? "")
        _category = State(initialValue: book?.category ?? "Computing")
        _copies = State(initialValue: book == nil ? "5" : "0")
        _summary = State(initialValue: book?.shownSummary ?? "")
    }

    private var isComplete: Bool {
        let isFilled = [title, author, category, summary].allSatisfy { !clean($0).isEmpty }
        let number = Int(copies) ?? -1
        return isFilled && (0...99).contains(number)
    }

    var body: some View {
        DialogCard(title: book == nil ? t("A new book", "Sách mới") : t("Edit this book", "Sửa sách")) {
            fields.multilineTextAlignment(.leading)
            if book == nil { coverPicker }
            CrayonButton(book == nil ? t("Add to the shelf", "Đưa lên kệ") : t("Save changes", "Lưu thay đổi"), action: save)
                .disabled(!isComplete)
                .padding(.top, 6)
            if let book { hideButton(book) }
            CrayonButton(t("Cancel", "Hủy"), .paper) { router.dialog = nil }
        }
    }

    @ViewBuilder
    private var fields: some View {
        CrayonField(prompt: "", text: $title, title: t("Title", "Tên sách"))
        CrayonField(prompt: "", text: $author, title: t("Author", "Tác giả"))
        HStack(alignment: .top, spacing: 12) {
            CrayonField(prompt: "", text: $category, title: t("Category", "Thể loại"))
            CrayonField(prompt: "0", text: $copies, kind: .number,
                        title: book == nil ? t("Copies", "Số cuốn") : t("Add copies", "Thêm cuốn"))
                .frame(width: 110)
        }
        CrayonField(prompt: "", text: $summary, kind: .long(3...6), title: t("Summary", "Tóm tắt"))
    }

    private var coverPicker: some View {
        HStack(spacing: 16) {
            CoverView(book: draft, width: 96)
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(ClothColor.allCases) { color in
                        Button { cloth = color } label: {
                            Circle()
                                .fill(Color(hex: color.shades.light))
                                .padding(6)
                                .overlay { Circle().strokeBorder(Palette.ink, lineWidth: cloth == color ? 3 : 0) }
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(color.label)
                        .accessibilityAddTraits(cloth == color ? .isSelected : [])
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                    ForEach(Emblem.allCases) { item in
                        Button { emblem = item } label: {
                            Image(systemName: item.symbol)
                                .font(.system(size: 21, weight: .bold))
                                .frame(width: 44, height: 44)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .strokeBorder(Palette.ink, lineWidth: emblem == item ? 3 : 0)
                                }
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityAddTraits(emblem == item ? .isSelected : [])
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func hideButton(_ book: LibraryBook) -> some View {
        if book.isHidden {
            CrayonButton(t("Show again", "Hiện lại"), .leaf) {
                router.dialog = nil
                withAnimation(.hop) { store.setHidden(false, book) }
            }
        } else {
            CrayonButton(t("Hide book", "Ẩn sách"), .reject) { askToHide(book) }
        }
    }

    private func askToHide(_ book: LibraryBook) {
        guard store.canHide(book) else {
            router.ask("d-book", t("You cannot hide it yet", "Chưa ẩn được"),
                       t("Someone still has this book, or asked for it.", "Còn người đang mượn hoặc đang chờ cuốn này."),
                       [DialogAction(title: "OK", fill: .sun)])
            return
        }
        router.ask("d-cloud", t("Hide this book?", "Ẩn cuốn này?"),
                   book.title + "\n" + t("Borrowers will not see it. Its history stays.",
                                         "Người mượn sẽ không thấy. Lịch sử vẫn còn."),
                   [DialogAction(title: t("Hide it", "Ẩn"), fill: .reject) {
                       withAnimation(.hop) { store.setHidden(true, book) }
                   }, .cancel(t("Keep it", "Giữ lại"))])
    }

    /// Sách mới đang điền dở, dùng cho bìa xem trước và lúc lưu.
    private var draft: LibraryBook {
        LibraryBook(id: "draft", title: clean(title).isEmpty ? t("Title", "Tên sách") : clean(title),
             author: clean(author).isEmpty ? t("Author", "Tác giả") : clean(author),
             category: clean(category), code: "", summary: clean(summary),
             tint: cloth.shades.tint, cover: .printed(cloth: cloth, emblem: emblem))
    }

    private func save() {
        var result: LibraryBook
        if let book {
            result = book
            result.title = clean(title)
            result.author = clean(author)
            result.category = clean(category)
            if clean(summary) != book.shownSummary {
                result.summary = clean(summary)
                result.summaryVi = ""
            }
        } else {
            result = LibraryBook(id: UUID().uuidString, title: draft.title, author: draft.author, category: draft.category,
                          code: store.newCode(for: draft.category), summary: draft.summary,
                          tint: draft.tint, cover: draft.cover)
        }
        router.dialog = nil
        withAnimation(.hop) { store.save(result, newCopies: Int(copies) ?? 0) }
    }

    private func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
