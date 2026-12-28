import SwiftUI

struct ManageCategoriesPage: View {
    @Environment(LibraryStore.self) private var store
    let back: () -> Void
    let filter: (String) -> Void
    @State private var query = ""

    var body: some View {
        let counts = Dictionary(grouping: store.books, by: { $0.categoryID ?? "" }).mapValues { $0.count }
        LibraryPage(title: t("Categories", "Thể loại"), back: back) {
            Card { CategoryEntryForm { _ in query = "" } }
            CrayonField(prompt: t("Find a category", "Tìm thể loại"), text: $query)
            Card {
                let options = store.categoryOptions(query)
                if options.isEmpty { SoftText(t("No matching categories.", "Chưa có thể loại phù hợp.")) }
                ForEach(options) { item in
                    CatalogChoiceRow(title: store.categoryLabel(item), symbol: "chevron.right",
                                     detail: t("Books", "Số đầu sách") + " · " + String(counts[item.id, default: 0])) {
                        filter(item.id)
                    }
                    if item.id != options.last?.id { DashedLine() }
                }
            }
        }
    }
}

struct ManageAuthorsPage: View {
    @Environment(LibraryStore.self) private var store
    let back: () -> Void
    @State private var query = ""
    @State private var editing: Author?
    @State private var creating = false

    var body: some View {
        if creating || editing != nil {
            LibraryPage(title: editing == nil ? t("New author", "Thêm tác giả") : t("Birth year", "Năm sinh"),
                        back: close) {
                Card { AuthorEntryForm(existing: editing) { _ in query = ""; close() } }
            }
        } else {
            LibraryPage(title: t("Authors", "Tác giả"), back: back) {
                CrayonButton(t("+ New author", "+ Thêm tác giả"), isSmall: true) { creating = true }
                CrayonField(prompt: t("Name, birth year or ID", "Tên, năm sinh hoặc mã"), text: $query)
                SoftText(t("Tap an author to update their birth year.", "Chọn tác giả để cập nhật năm sinh."))
                Card {
                    let options = store.directory.search(query)
                    if options.isEmpty { SoftText(t("No matching authors.", "Chưa có tác giả phù hợp.")) }
                    ForEach(options) { person in
                        CatalogChoiceRow(title: store.directory.label(person.id), symbol: "pencil",
                                         detail: person.birthYear == nil ? t("Year unknown", "Chưa rõ năm sinh") : nil) {
                            editing = person
                        }
                        if person.id != options.last?.id { DashedLine() }
                    }
                }
            }
        }
    }

    private func close() {
        creating = false
        editing = nil
    }
}

struct CategoryEntryForm: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var name = ""
    let created: (String) -> Void

    var body: some View {
        let problem = store.categoryProblem(name)
        VStack(alignment: .leading, spacing: 12) {
            CrayonField(prompt: t("e.g. Poetry", "Ví dụ Văn học"), text: $name,
                        title: t("Category name", "Tên thể loại"))
            if !name.isEmpty, let problem { StatusText(problem, .warn) }
            CrayonButton(t("+ Create category", "+ Tạo thể loại"), isSmall: true) {
                store.createCategory(name) { id in
                    name = ""
                    router.say(t("Category created", "Đã tạo thể loại"))
                    created(id)
                }
            }
            .disabled(store.saving || problem != nil)
        }
        .multilineTextAlignment(.leading)
    }
}

struct AuthorEntryForm: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    let existing: Author?
    let saved: (String) -> Void
    @State private var name: String
    @State private var year: String
    @State private var confirmed = false

    init(existing: Author? = nil, saved: @escaping (String) -> Void) {
        self.existing = existing
        self.saved = saved
        _name = State(initialValue: existing?.name ?? "")
        _year = State(initialValue: existing?.birthYear.map { String($0) } ?? "")
    }

    private var validYear: Bool {
        if year.isEmpty { return true }
        guard year.count <= 4, year.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int64(year) else { return false }
        return (1...CatalogService.currentYear).contains(value)
    }

    var body: some View {
        let clean = CategoryName.clean(name)
        let value = Int64(year)
        let matches = store.directory.matches(clean, year: value).filter { $0.id != existing?.id }
        let duplicate = validYear && !matches.isEmpty
        VStack(alignment: .leading, spacing: 12) {
            if let existing {
                Text(store.directory.label(existing.id)).font(LibraryFont.title(18))
                SoftText("#" + existing.id, size: 13)
            } else {
                CrayonField(prompt: "", text: $name, title: t("Full name", "Họ tên"))
                if clean.unicodeScalars.count > 255 { StatusText(t("Up to 255 characters.", "Tối đa 255 ký tự."), .warn) }
            }
            CrayonField(prompt: t("Optional", "Không bắt buộc"), text: $year, kind: .number,
                        title: t("Birth year", "Năm sinh"))
            if !validYear {
                StatusText(t("Enter a valid year up to today.", "Năm sinh phải từ 1 đến năm hiện tại."), .warn)
            } else if duplicate {
                StatusText(t("An author already matches these details.", "Đã có tác giả trùng thông tin này."), .warn)
                Toggle(t("This is a different person", "Đây là người khác"), isOn: $confirmed)
                    .font(LibraryFont.bold(15))
            }
            CrayonButton(existing == nil ? t("Create author", "Tạo tác giả") : t("Save year", "Lưu năm sinh")) {
                store.saveAuthor(existing, name: clean, year: value) { id in
                    router.say(t("Author saved", "Đã lưu tác giả"))
                    saved(id)
                }
            }
            .disabled(store.saving || clean.isEmpty || clean.unicodeScalars.count > 255 || !validYear ||
                      (duplicate && !confirmed) || (existing != nil && existing?.birthYear == value))
        }
        .multilineTextAlignment(.leading)
        .onChange(of: name) { confirmed = false }
        .onChange(of: year) { confirmed = false }
    }
}

struct CatalogChoiceRow: View {
    let title: String
    let symbol: String
    var detail: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(LibraryFont.bold(16))
                    if let detail { SoftText(detail, size: 14) }
                }
                Spacer(minLength: 0)
                Image(systemName: symbol).font(.system(size: 18, weight: .bold))
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }
}
