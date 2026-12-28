import SwiftUI

struct CatalogView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var isSearching = false
    @State private var search = ""

    private var categories: [String?] {
        var list: [String?] = [nil]
        for book in store.shelfBooks {
            let key = book.categoryID ?? ""
            if !list.contains(key) { list.append(key) }
        }
        return list
    }

    private func categoryLabel(_ id: String?) -> String {
        guard let id else { return t("All", "Tất cả") }
        if let item = store.activeCategories.first(where: { $0.id == id }) { return store.categoryLabel(item) }
        let book = store.shelfBooks.first { ($0.categoryID ?? "") == id }
        return BookCategory.label(book?.category ?? "Other")
    }

    private var found: [LibraryBook] {
        let word = search.trimmingCharacters(in: .whitespaces).lowercased()
        let showsAll = !categories.dropFirst().contains(router.categoryID)
        return store.shelfBooks.filter { book in
            let inCategory = showsAll || (book.categoryID ?? "") == router.categoryID
            let texts = [book.title, book.author, store.directory.byline(book.authorIDs, showYears: true), book.category, BookCategory.label(book.category), book.code]
            return inCategory && (word.isEmpty || texts.contains { $0.localizedStandardContains(word) })
        }
    }

    var body: some View {
        @Bindable var router = router
        let books = found
        let index = min(router.shelfIndex, max(0, books.count - 1))

        ScrollView {
            VStack(spacing: 8) {
                header.rises(0)
                Group {
                    if isSearching {
                        CrayonField(prompt: t("Title, author, category or code", "Tên, tác giả, thể loại hoặc mã"),
                                    text: $search)
                            .padding(.vertical, 2)
                    } else {
                        ChipRow(options: categories, selection: $router.categoryID, label: categoryLabel)
                    }
                }
                .rises(1)
                if books.isEmpty {
                    EmptyPage(drawing: "d-find", title: t("No book found", "Không tìm thấy sách"),
                              message: t("Try another word.", "Thử từ khác xem sao."))
                } else {
                    BookShelf(books: books, index: $router.shelfIndex) { router.openBook = $0 }
                        .padding(.horizontal, -Palette.margin)
                        .rises(2)
                    BookCaption(book: books[index], index: $router.shelfIndex, count: books.count).rises(3)
                    BorrowButton(book: books[index]).rises(4)
                }
            }
            .padding(.horizontal, Palette.margin)
            .padding(.top, 8)
            .padding(.bottom, Palette.tabBarHeight + 34)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: router.categoryID) { router.shelfIndex = 0 }
        .onChange(of: search) { router.shelfIndex = 0 }
    }

    private var header: some View {
        HStack {
            PageTitle(t("Catalog", "Kệ sách"))
            Spacer()
            Button {
                withAnimation(.hop) { isSearching.toggle() }
                search = ""
                router.categoryID = nil
                router.shelfIndex = 0
            } label: {
                Drawing("d-find", 36).frame(width: 48, height: 48).contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(t("Search", "Tìm"))
        }
        .frame(minHeight: 48)
    }
}

/// Tên, tác giả, số cuốn còn lại, tóm tắt và hai mũi tên.
private struct BookCaption: View {
    let book: LibraryBook
    @Binding var index: Int
    let count: Int

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                arrow("arrow.left", t("Previous book", "Sách trước"), -1)
                VStack(spacing: 2) {
                    Text(book.title).font(LibraryFont.title(20))
                    SoftText(book.author)
                    AvailabilityText(book: book)
                }
                .frame(maxWidth: .infinity, minHeight: 82, alignment: .top)
                .id(book.id)
                .transition(.offset(y: 10).combined(with: .opacity))
                arrow("arrow.right", t("Next book", "Sách sau"), 1)
            }
            Text(book.shownSummary)
                .font(LibraryFont.body(15))
                .lineLimit(4, reservesSpace: true)
        }
        .foregroundStyle(Palette.ink)
        .multilineTextAlignment(.center)
    }

    private func arrow(_ symbol: String, _ label: String, _ step: Int) -> some View {
        let next = min(index, count - 1) + step
        return RoundButton(symbol: symbol, label: label, fill: .sky) {
            withAnimation(.hop) { index = next }
        }
        .opacity((0..<count).contains(next) ? 1 : 0)
        .disabled(!(0..<count).contains(next))
    }
}

/// Nút Borrow: đổi chữ và màu theo tình trạng của cuốn sách.
struct BorrowButton: View {
    let book: LibraryBook
    var onAdded: () -> Void = {}
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        if store.freeCopies(of: book.id).isEmpty {
            CrayonButton(t("Out of stock", "Hết sách"), .off) {}.disabled(true)
        } else if store.basket.contains(book.id) {
            CrayonButton(t("In your basket", "Đã có trong giỏ"), .leaf) { router.go(to: 1) }
        } else {
            CrayonButton(t("Borrow", "Mượn")) {
                store.addToBasket(book)
                router.flyingBook = book
                onAdded()
            }
        }
    }
}

// MARK: - Kệ sách

/// Kệ gồm các gáy sách, cuốn ở giữa xoay ra cho thấy bìa. Vuốt ngang hoặc bấm vào gáy để chọn.
struct BookShelf: View {
    let books: [LibraryBook]
    @Binding var index: Int
    let open: (LibraryBook) -> Void
    @GestureState(resetTransaction: Transaction(animation: .hop)) private var drag: CGFloat = 0
    private let step: CGFloat = 110         // vuốt bao xa thì qua một cuốn

    private var current: Int { min(index, books.count - 1) }

    /// Vị trí đang xem, có phần lẻ khi ngón tay còn kéo.
    private var position: Double {
        min(Double(books.count) - 0.7, max(-0.3, Double(current) - Double(drag / step)))
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                Color.clear
                    .frame(height: 18)
                    .frame(maxWidth: .infinity)
                    .crayonBox(.plank)
                    .padding(.horizontal, -10)
                    .padding(.bottom, 6)
                ForEach(Array(books.enumerated()), id: \.element.id) { place, book in
                    ShelfBook(book: book, offset: Double(place) - position)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottom)
            .clipped()
            .contentShape(.rect)
            .onTapGesture { point in tap(point.x - geometry.size.width / 2) }
        }
        .frame(height: 326)
        .gesture(
            DragGesture(minimumDistance: 12)
                .updating($drag) { value, state, _ in state = value.translation.width }
                .onEnded { value in
                    let target = Double(current) - Double(value.predictedEndTranslation.width / step)
                    move(to: Int(target.rounded()))
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(books[current].title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(books[current]) }
    }

    private func tap(_ x: CGFloat) {
        guard abs(x) >= 108 else { return open(books[current]) }
        let away = 1 + max(0, Int(((abs(x) - 146) / 50).rounded()))
        move(to: current + (x > 0 ? away : -away))
    }

    private func move(to target: Int) {
        withAnimation(.hop) { index = min(books.count - 1, max(0, target)) }
    }
}

/// Một cuốn sách 3D ghép từ hai mặt: gáy và bìa, chung một cạnh.
/// `offset` = 0 là cuốn ở giữa, 1 là cuốn kế bên phải.
private struct ShelfBook: View {
    let book: LibraryBook
    let offset: Double
    private let coverWidth: CGFloat = 205
    private let spineWidth: CGFloat = 44
    private let height: CGFloat = 287

    var body: some View {
        let near = min(1, abs(offset))
        let turn = near * near * (3 - 2 * near)             // 0 = thấy bìa, 1 = chỉ thấy gáy
        let angle = 12 + 77.5 * turn
        let radians: Double = angle * .pi / 180
        let spineSeen: CGFloat = spineWidth * CGFloat(sin(radians))
        let coverSeen: CGFloat = coverWidth * CGFloat(cos(radians))
        let distance: CGFloat = CGFloat(near) * 146 + CGFloat(max(0, abs(offset) - 1)) * 50
        let center: CGFloat = offset < 0 ? -distance : distance
        let edge: CGFloat = center + (spineSeen - coverSeen) / 2     // cạnh chung của gáy và bìa

        ZStack {
            CoverView(book: book, width: coverWidth)
                .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.25)
                .offset(x: edge + coverWidth / 2)
                .opacity(turn > 0.97 ? 0 : 1)
            SpineView(book: book, width: spineWidth, height: height)
                .rotation3DEffect(.degrees(angle - 90), axis: (x: 0, y: 1, z: 0), anchor: .trailing, perspective: 0.25)
                .offset(x: edge - spineWidth / 2)
        }
        .frame(width: coverWidth, height: height)
        .offset(y: -6 * (1 - turn))
        .padding(.bottom, 25)
        .zIndex(20 - abs(offset) * 4)
    }
}
