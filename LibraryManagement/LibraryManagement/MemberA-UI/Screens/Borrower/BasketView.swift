import SwiftUI

/// Giỏ chứa bao nhiêu cuốn cũng được, nhưng mỗi lần chỉ tick tối đa 2 cuốn để mượn.
struct BasketView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let limit = store.booksLeftToBorrow

        LibraryPage(title: t("My Basket", "Giỏ sách")) {
            if store.basket.isEmpty {
                EmptyPage(drawing: "bigbasket", title: t("Your basket is empty", "Giỏ đang trống"),
                          message: t("Tap Borrow under any book to add it here.", "Bấm Mượn dưới cuốn sách để thêm vào đây."),
                          width: 240, height: 140) {
                    CrayonButton(t("Go to the shelf", "Tới kệ sách")) { router.go(to: 0) }
                }
            } else {
                Text(limit > 0
                     ? t("You can borrow 2 books at a time. Tick the ones you want now.",
                         "Mỗi người mượn tối đa 2 cuốn. Tick cuốn bạn muốn mượn bây giờ.")
                     : t("You already have 2 books. Return one to borrow more.",
                         "Bạn đang giữ đủ 2 cuốn. Trả bớt rồi mượn tiếp nhé."))
                    .font(LibraryFont.bold())
                    .foregroundStyle(Palette.ink)
                    .rises(1)
                ForEach(Array(store.basket.enumerated()), id: \.element) { order, bookID in
                    BasketRow(book: store.book(bookID)).rises(order + 2)
                }
                if limit > 0 {
                    CrayonButton(store.ticked.isEmpty
                                 ? t("Tick a book first", "Tick chọn sách trước")
                                 : t("Send borrow request (\(store.ticked.count)/\(limit))",
                                     "Gửi yêu cầu mượn (\(store.ticked.count)/\(limit))"), action: askToSend)
                        .disabled(store.ticked.isEmpty)
                        .rises(6)
                }
            }
        }
    }

    private func askToSend() {
        let count = store.ticked.count
        router.ask("d-letter", t("Send this request?", "Gửi yêu cầu này?"),
                   t("\(count) \(count == 1 ? "book" : "books") will go to the library staff.",
                     "\(count) cuốn sẽ được gửi tới nhân viên."),
                   [DialogAction(title: t("Send it", "Gửi"), fill: .sun) {
                       store.sendRequest()
                       withAnimation { router.showsRequestSent = true }
                   }, .cancel(t("Not yet", "Khoan đã"))])
    }
}

private struct BasketRow: View {
    let book: LibraryBook
    @Environment(LibraryStore.self) private var store

    var body: some View {
        let isOn = store.ticked.contains(book.id)
        let canTick = store.canTick(book.id)

        Card {
            HStack(spacing: 14) {
                Button {
                    withAnimation(.hop) { store.toggleTick(book.id) }
                } label: {
                    TickBox(isOn: isOn)
                }
                .buttonStyle(PressStyle())
                .disabled(!canTick)
                .opacity(canTick ? 1 : 0.35)
                .accessibilityLabel(book.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])

                BookRow(book: book, coverWidth: 58) { SoftText(book.author) }
                    .opacity(canTick ? 1 : 0.55)

                Button {
                    withAnimation(.hop) { store.removeFromBasket(book.id) }
                } label: {
                    Drawing("d-cross", 22).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(t("Remove \(book.title)", "Bỏ \(book.title)"))
            }
        }
    }
}

private struct TickBox: View {
    let isOn: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(isOn ? Color(hex: 0x6FBF73) : .clear)
            RoundedRectangle(cornerRadius: 12).strokeBorder(isOn ? Color(hex: 0x2F7D3B) : Palette.ink, lineWidth: 3)
            if isOn {
                Image(systemName: "checkmark")
                    .font(.system(size: 21, weight: .heavy))
                    .foregroundStyle(.white)
                    .transition(.scale)
            }
        }
        .frame(width: 44, height: 44)
        .contentShape(.rect)
    }
}
