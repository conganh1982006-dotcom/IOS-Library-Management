import SwiftUI

/// Danh sách đầu sách: thêm, sửa, ẩn. Sách không bao giờ bị xóa hẳn.
struct ManageBooksView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    private enum Page { case books, categories, authors }
    @State private var page = Page.books
    @State private var filterID: String?

    var body: some View {
        switch page {
        case .books: list
        case .categories:
            ManageCategoriesPage(back: { page = .books }) { id in
                filterID = id
                page = .books
            }
        case .authors: ManageAuthorsPage { page = .books }
        }
    }

    private var list: some View {
        let filter = store.activeCategories.first { $0.id == filterID }
        let books = store.books.filter { filter == nil || $0.categoryID == filterID }
        return LibraryPage(title: t("All Books", "Tất cả sách")) {
            HStack(spacing: 12) {
                CrayonButton(t("Categories", "Thể loại"), .sky, isSmall: true) { page = .categories }
                CrayonButton(t("Authors", "Tác giả"), .sky, isSmall: true) { page = .authors }
            }
            CrayonButton(t("+ Add a new book", "+ Thêm sách mới"), isSmall: true) {
                filterID = nil
                router.show(.editBook(nil))
            }
                .rises(1)
            if let filter {
                Chip(title: BookCategory.label(filter.name) + "  ×", count: books.count, isOn: true) { filterID = nil }
                    .accessibilityHint(t("Clear filter", "Bỏ lọc"))
            }
            Card {
                if books.isEmpty { SoftText(t("No books here yet.", "Chưa có sách.")) }
                ForEach(books) { book in
                    Button { router.show(.editBook(book)) } label: {
                        HStack {
                            BookRow(book: book, coverWidth: 46) {
                                SoftText(book.author)
                                SoftText(BookCategory.label(book.category), size: 14)
                                if book.isHidden {
                                    StatusText(t("Hidden", "Đang ẩn"), .warn)
                                } else {
                                    AvailabilityText(book: book)
                                }
                            }
                            Image(systemName: "chevron.right").font(.system(size: 15, weight: .heavy))
                        }
                        .multilineTextAlignment(.leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    if book.id != books.last?.id { DashedLine() }
                }
            }
            .rises(2)
        }
    }
}
