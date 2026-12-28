import SwiftUI

/// Danh sách đầu sách: thêm, sửa, ẩn. Sách không bao giờ bị xóa hẳn.
struct ManageBooksView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        LibraryPage(title: t("All Books", "Tất cả sách")) {
            CrayonButton(t("+ Add a new book", "+ Thêm sách mới"), isSmall: true) {
                store.whenReady { router.show(.editBook(nil)) }
            }
                .rises(1)
            Card {
                ForEach(store.books) { book in
                    Button { store.whenReady { router.show(.editBook(book)) } } label: {
                        HStack {
                            BookRow(book: book, coverWidth: 46) {
                                SoftText(book.author)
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
                    if book.id != store.books.last?.id { DashedLine() }
                }
            }
            .rises(2)
        }
    }
}
