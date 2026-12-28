import SwiftUI

/// Những gì đang hiện trên màn hình: tab, hộp thoại, thông báo, sách đang mở.
@Observable
final class Router {
    struct Leaving {
        let id: AnyHashable
        let stamp: String?
        var isSliding = false
    }

    var tab = 0
    var management: MCPanel?
    var dialog: AppDialog?
    var toast: String?
    var openBook: LibraryBook?
    var flyingBook: LibraryBook?           // bìa sách đang bay vào giỏ
    var showsRequestSent = false
    var isLoading = false
    private(set) var leaving: Leaving?

    // Kệ sách nhớ chỗ khi đổi tab.
    var shelfIndex = 0
    var categoryID: String?

    func go(to tab: Int) {
        toast = nil
        openBook = nil
        withAnimation(.hop) { self.tab = tab }
    }

    func reset() {
        tab = 0
        shelfIndex = 0
        categoryID = nil
        management = nil
        dialog = nil
        toast = nil
        openBook = nil
        flyingBook = nil
        showsRequestSent = false
        leaving = nil
    }

    func show(_ dialog: AppDialog.Kind) { self.dialog = AppDialog(kind: dialog) }

    func ask(_ icon: String?, _ title: String, _ message: String = "", _ actions: [DialogAction]) {
        show(.question(icon: icon, title: title, message: message, actions: actions))
    }

    func say(_ message: String) {
        withAnimation(.hop) { toast = message }
    }

    /// Cho thẻ `id` đóng dấu rồi trượt đi, xong mới đổi dữ liệu.
    func depart(_ id: some Hashable, stamp: String? = nil, then change: @escaping () -> Void) {
        guard leaving == nil else { return }
        guard !prefersCalm else { return change() }
        Task {
            withAnimation(.hop) { leaving = Leaving(id: AnyHashable(id), stamp: stamp) }
            if stamp != nil { try? await Task.sleep(for: .milliseconds(520)) }
            withAnimation(.easeIn(duration: 0.4)) { leaving?.isSliding = true }
            try? await Task.sleep(for: .milliseconds(420))
            withAnimation(.hop) { change() }
            leaving = nil
        }
    }
}

struct AppDialog: Identifiable {
    enum Kind {
        case question(icon: String?, title: String, message: String, actions: [DialogAction])
        case reject(LibraryRequest)
        case remind(Person)
        case chooseCopies(LibraryRequest)
        case damage(subject: String, save: (String) -> Void)
        case clearDebt(Person)
        case pay(Fine)
        case editBook(LibraryBook?)
    }

    let id = UUID()
    let kind: Kind
}

struct DialogAction: Identifiable {
    let id = UUID()
    let title: String
    let fill: CrayonFill
    var perform: () -> Void = {}

    /// Nút màu giấy, chỉ đóng hộp thoại.
    static func cancel(_ title: String = t("Cancel", "Hủy")) -> DialogAction {
        DialogAction(title: title, fill: .paper)
    }
}
