import SwiftUI

/// A button styled like the adjacent form fields. No arbitrary text can be saved.
struct CatalogSelectField: View {
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(LibraryFont.bold(14)).padding(.leading, 4)
            Button(action: action) {
                HStack(spacing: 8) {
                    Text(value).font(LibraryFont.bold(15)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 52)
                .crayonBox(.paper)
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(title)
            .accessibilityValue(value)
        }
    }
}

struct BookCategoryPicker: View {
    @Environment(LibraryStore.self) private var store
    @State private var search = ""
    @State private var creating = false
    let selectedID: String?
    let pick: (String) -> Void
    let back: () -> Void

    var body: some View {
        if creating {
            DialogCard(title: t("New category", "Thể loại mới")) {
                CategoryEntryForm(created: pick)
                CrayonButton(t("Back", "Quay lại"), .paper) { creating = false }.disabled(store.saving)
            }
        } else {
            DialogCard(title: t("Choose a category", "Chọn thể loại")) {
                CrayonField(prompt: t("Find a category", "Tìm thể loại"), text: $search)
                CrayonButton(t("+ New category", "+ Thêm thể loại"), .sky, isSmall: true) { creating = true }
                let options = store.categoryOptions(search)
                if options.isEmpty { SoftText(t("No matching categories.", "Chưa có thể loại phù hợp.")) }
                ForEach(options) { option in
                    CatalogChoiceRow(title: store.categoryLabel(option),
                                     symbol: selectedID == option.id ? "checkmark.circle.fill" : "circle") {
                        pick(option.id)
                    }
                    .accessibilityAddTraits(selectedID == option.id ? .isSelected : [])
                    if option.id != options.last?.id { DashedLine() }
                }
                CrayonButton(t("Cancel", "Hủy"), .paper, action: back)
            }
        }
    }
}

/// Draft selection is ordered, independent of the search results. Only Done changes the book form.
struct BookAuthorsPicker: View {
    @Environment(LibraryStore.self) private var store
    @State private var ids: [String]
    @State private var search = ""
    @State private var creating = false
    let pick: ([String]) -> Void
    let back: () -> Void

    init(selected: [String], pick: @escaping ([String]) -> Void, back: @escaping () -> Void) {
        _ids = State(initialValue: selected)
        self.pick = pick
        self.back = back
    }

    var body: some View {
        if creating {
            DialogCard(title: t("New author", "Thêm tác giả")) {
                AuthorEntryForm { id in
                    if !ids.contains(id) { ids.append(id) }
                    search = ""
                    creating = false
                }
                CrayonButton(t("Back", "Quay lại"), .paper) { creating = false }.disabled(store.saving)
            }
        } else {
            DialogCard(title: t("Choose authors", "Chọn tác giả")) {
                SoftText(t("Select in cover order. Tap a selected name to remove it.",
                           "Chọn theo thứ tự trên bìa. Chạm lại để bỏ chọn."), size: 14)
                selectedRows
                CrayonButton(t("Done", "Xong") + " (\(ids.count))", isSmall: true) { pick(ids) }
                    .disabled(!store.directory.canUse(ids) || store.saving)
                CrayonButton(t("Cancel", "Hủy"), .paper, isSmall: true, action: back)
                DashedLine()
                CrayonField(prompt: t("Name, birth year or ID", "Tên, năm sinh hoặc mã"), text: $search)
                CrayonButton(t("+ New author", "+ Thêm tác giả"), .sky, isSmall: true) { creating = true }
                options
            }
        }
    }

    @ViewBuilder private var selectedRows: some View {
        ForEach(ids, id: \.self) { id in
            let index = (ids.firstIndex(of: id) ?? 0) + 1
            let title = String(index) + ". " + store.directory.label(id)
            CatalogChoiceRow(title: title, symbol: "minus.circle",
                             detail: store.directory.canUse([id]) ? nil : t("Unavailable. Remove this author.",
                                                                          "Không còn dùng. Hãy bỏ chọn.")) {
                ids.removeAll { $0 == id }
            }
            .accessibilityHint(t("Remove author", "Bỏ tác giả"))
        }
    }

    @ViewBuilder private var options: some View {
        let people = store.directory.search(search).filter { !ids.contains($0.id) }
        if people.isEmpty { SoftText(t("No other matching authors.", "Không còn tác giả phù hợp.")) }
        ForEach(people) { person in
            CatalogChoiceRow(title: store.directory.label(person.id), symbol: "plus.circle",
                             detail: person.birthYear == nil ? t("Year unknown", "Chưa rõ năm sinh") : nil) {
                ids.append(person.id)
                search = ""
            }
            if person.id != people.last?.id { DashedLine() }
        }
    }
}
