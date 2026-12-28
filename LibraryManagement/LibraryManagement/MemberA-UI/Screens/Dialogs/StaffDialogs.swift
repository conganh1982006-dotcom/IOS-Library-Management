import SwiftUI

/// Giao sách: chọn đúng một Copy ID cho mỗi cuốn, không trùng nhau.
struct ChooseCopiesDialog: View {
    let request: LibraryRequest
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var picked: [String]

    init(request: LibraryRequest) {
        self.request = request
        _picked = State(initialValue: Array(repeating: "", count: request.bookIDs.count))
    }

    private var hasTwin: Bool {
        let chosen = picked.filter { !$0.isEmpty }
        return Set(chosen).count < chosen.count
    }

    var body: some View {
        let name = store.person(request.personID).name

        DialogCard(icon: "d-book", title: t("Which copies?", "Giao cuốn nào?"),
                   message: t("Choose a copy for each book of \(name).", "Chọn mã cho từng cuốn của \(name).")) {
            ForEach(request.bookIDs.indices, id: \.self) { index in
                CopyMenu(book: store.book(request.bookIDs[index]), picked: $picked[index])
            }
            if hasTwin {
                StatusText(t("Each book needs its own copy.", "Mỗi cuốn phải có mã riêng."), .bad)
            }
            CrayonButton(t("Hand over", "Giao sách"), action: handOver)
                .disabled(hasTwin || picked.contains(""))
                .padding(.top, 6)
            CrayonButton(t("Cancel", "Hủy"), .paper) { router.dialog = nil }
        }
    }

    private func handOver() {
        let copies = picked, name = store.person(request.personID).name
        router.dialog = nil
        router.depart(request.id, stamp: "d-check") {
            store.handOver(request, copyIDs: copies)
            router.say(t("Handed over to \(name)", "Đã giao cho \(name)"))
        }
    }
}

private struct CopyMenu: View {
    let book: LibraryBook
    @Binding var picked: String
    @Environment(LibraryStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(book.title).font(LibraryFont.bold(14)).padding(.leading, 4)
            Menu {
                ForEach(store.freeCopies(of: book.id)) { copy in
                    Button(copy.id) { picked = copy.id }
                }
            } label: {
                HStack {
                    Text(picked.isEmpty ? t("Choose a copy", "Chọn mã cuốn") : picked).font(LibraryFont.bold())
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 15, weight: .heavy))
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 52)
                .crayonBox(.paper)
                .contentShape(.rect)
            }
        }
        .multilineTextAlignment(.leading)
    }
}

enum DamageKind: String, CaseIterable, Identifiable {
    case torn, water, drawn, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .torn: t("Torn pages", "Rách trang")
        case .water: t("Water", "Dính nước")
        case .drawn: t("Drawn on", "Bị vẽ lên")
        case .other: t("Other", "Khác")
        }
    }
}

/// Báo hỏng: phải chọn lý do mới lưu được.
struct DamageDialog: View {
    let subject: String
    let save: (String) -> Void      // nhận lý do và ghi chú
    @Environment(Router.self) private var router
    @State private var kind: DamageKind?
    @State private var notes = ""

    private var report: String {
        let extra = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return [kind?.label ?? "", String(extra.prefix(400))].filter { !$0.isEmpty }.joined(separator: ": ")
    }

    var body: some View {
        DialogCard(icon: "d-pencil", title: t("What happened?", "Sách bị gì?"), message: subject) {
            ChoiceGrid(options: DamageKind.allCases, selection: $kind, onFill: .reject) { $0.label }
            CrayonField(prompt: t("Notes (optional)", "Ghi chú (nếu có)"), text: $notes, kind: .long(2...4))
                .multilineTextAlignment(.leading)
                .padding(.vertical, 6)
            CrayonButton(t("Save report", "Lưu"), .reject) {
                let reason = report
                router.dialog = nil
                save(reason)
            }
            .disabled(kind == nil)
            CrayonButton(t("Cancel", "Hủy"), .paper) { router.dialog = nil }
        }
    }
}
