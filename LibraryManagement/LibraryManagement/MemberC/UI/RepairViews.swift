import SwiftUI
import Foundation

/// Đếm các bản sao, không đếm số báo cáo. Một cuốn có thể có nhiều lỗi.
struct MCRepairGroups: View {
    @Environment(LibraryStore.self) private var store
    @State private var expanded: String?

    var body: some View {
        let grouped = Dictionary(grouping: store.copiesToFix, by: \.bookID)
        let keys = grouped.keys.sorted { store.book($0).title < store.book($1).title }
        Card {
            Text(t("Damage by title", "Hư hỏng theo đầu sách")).font(LibraryFont.title(18))
            ForEach(keys, id: \.self) { key in
                let copies = grouped[key] ?? []
                Button {
                    withAnimation(.hop) { expanded = expanded == key ? nil : key }
                } label: {
                    HStack {
                        Text(store.book(key).title).multilineTextAlignment(.leading)
                        Spacer()
                        Text(String(copies.count)).bold()
                        Image(systemName: expanded == key ? "chevron.up" : "chevron.down")
                    }.frame(minHeight: 44).contentShape(.rect)
                }.buttonStyle(PressStyle())
                if expanded == key {
                    ForEach(copies) { copy in
                        ForEach(store.reports.filter { $0.copyId == copy.id && $0.state != .resolved }) { report in
                            SoftText(copy.id + " · " + report.reason)
                        }
                    }
                    CopyList(copies: copies)
                }
            }
        }
    }
}

struct MCCopyList: View {
    @Environment(LibraryStore.self) private var store
    @State private var word = ""
    var body: some View {
        List {
            NavigationLink(t("Report damage", "Báo hư")) { MCDamageForm(first: nil) }
            ForEach(store.copies.filter { copy in
                word.isEmpty || (copy.id + " " + store.book(copy.bookID).title).localizedCaseInsensitiveContains(word)
            }) { copy in
                NavigationLink { MCCopyPage(copy: copy) } label: {
                    VStack(alignment: .leading) {
                        Text(store.book(copy.bookID).title)
                        Text(copy.id + " · " + copy.status.label).font(.caption)
                    }
                }
            }
        }
        .navigationTitle(t("Copies", "Bản sao"))
        .searchable(text: $word, prompt: t("Title or ID", "Tên sách hoặc mã"))
    }
}

struct MCDamageForm: View {
    let first: LibraryCopy?
    @Environment(LibraryStore.self) private var store
    @State private var firstID = ""
    @State private var secondID = ""
    @State private var reason = ""
    @State private var secondReason = ""

    private var options: [LibraryCopy] {
        store.copies.filter { $0.status != .lost && $0.status != .borrowed }
    }

    private var command: MemberCCommand? {
        guard !firstID.isEmpty, Validators.optional(reason) != nil else { return nil }
        var entries = [DamageEntry(copyId: firstID, reason: reason)]
        if !secondID.isEmpty {
            guard firstID != secondID, Validators.optional(secondReason) != nil else { return nil }
            entries.append(DamageEntry(copyId: secondID, reason: secondReason))
        }
        return .damage(entries)
    }

    var body: some View {
        Form {
            Section(t("First copy", "Cuốn thứ nhất")) {
                if let first { Text(first.id) } else { picker($firstID, excluding: secondID) }
                reasonField($reason)
            }
            Section(t("Second copy (optional)", "Cuốn thứ hai (tùy chọn)")) {
                picker($secondID, excluding: firstID)
                if !secondID.isEmpty { reasonField($secondReason) }
            }
            MCSaveButton(title: t("Submit report", "Lưu báo cáo"), command: command)
        }
        .navigationTitle(t("Report damage", "Báo hư"))
        .onAppear { if let first { firstID = first.id } }
    }

    private func reasonField(_ text: Binding<String>) -> some View {
        TextField(t("What happened?", "Tình trạng và nguyên nhân"), text: text, axis: .vertical).lineLimit(2...6)
    }

    private func picker(_ id: Binding<String>, excluding other: String) -> some View {
        Picker(t("Copy ID", "Mã cuốn"), selection: id) {
            Text(t("None", "Chưa chọn")).tag("")
            ForEach(options.filter { $0.id != other }) { copy in
                Text(copy.id + " · " + store.book(copy.bookID).title).tag(copy.id)
            }
        }.pickerStyle(.navigationLink)
    }
}

struct MCCopyPage: View {
    let copy: LibraryCopy
    @Environment(LibraryStore.self) private var store
    @State private var shelf = ""
    @State private var barcode = ""
    @State private var condition = ""
    @State private var retirement = ""

    var body: some View {
        Form {
            Section {
                Text(store.book(copy.bookID).title).font(.headline)
                Text(copy.id).textSelection(.enabled)
                Text(copy.status.label)
                if copy.status != .borrowed && copy.status != .lost {
                    NavigationLink(t("Report damage", "Báo hư")) { MCDamageForm(first: copy) }
                }
            }
            ForEach(store.reports.filter { $0.copyId == copy.id && $0.state != .resolved }) { report in
                MCIssueSection(report: report)
            }
            if store.me?.role == .admin { adminControls }
        }
        .navigationTitle(t("Copy details", "Thông tin bản sao"))
        .onAppear {
            shelf = copy.shelf ?? ""
            barcode = copy.barcode ?? ""
            condition = copy.grade ?? ""
        }
    }

    @ViewBuilder private var adminControls: some View {
        Section(t("Inventory", "Kho sách")) {
            TextField(t("Shelf", "Vị trí kệ"), text: $shelf)
            TextField(t("Barcode · permanent", "Mã vạch · cấp một lần"), text: $barcode)
                .autocorrectionDisabled().disabled(copy.barcode != nil)
            Picker(t("Condition", "Tình trạng"), selection: $condition) {
                Text("—").tag("")
                ForEach(CopyCondition.allCases, id: \.rawValue) { grade in Text(grade.rawValue).tag(grade.rawValue) }
            }
            MCSaveButton(title: t("Save details", "Lưu thông tin"),
                         command: .copyInfo(copy: copy.id, condition: CopyCondition(rawValue: condition), shelf: shelf, barcode: barcode))
        }
        if copy.status == .available || copy.status == .lost {
            Section {
                TextField(t("Retirement reason", "Lý do thanh lý"), text: $retirement)
                MCSaveButton(title: t("Retire permanently", "Thanh lý vĩnh viễn"),
                             command: Validators.optional(retirement) == nil ? nil : .retire(copy: copy.id, reason: retirement))
            } footer: {
                Text(t("This copy cannot return to stock after retirement.", "Cuốn đã thanh lý sẽ không thể đưa lại vào kho."))
            }
        }
    }
}

private struct MCIssueSection: View {
    let report: DamageReport
    @State private var resolution = ""
    @State private var cost = ""
    private var command: MemberCCommand? {
        guard Validators.optional(resolution) != nil else { return nil }
        if !cost.isEmpty {
            guard let value = Int64(cost), (0...1_000_000_000_000).contains(value) else { return nil }
        }
        return .resolve(report: report.id, resolution: resolution, cost: Int64(cost))
    }
    var body: some View {
        Section(report.state == .open ? t("Open", "Chưa xử lý") : t("Under repair", "Đang sửa")) {
            Text(report.reason).font(.headline)
            Text(report.id).font(.caption).textSelection(.enabled)
            if report.state == .open {
                MCSaveButton(title: t("Start repair", "Bắt đầu sửa"), command: .repair(report.id))
            }
            TextField(t("Resolution", "Cách xử lý"), text: $resolution, axis: .vertical)
            TextField(t("Repair cost (optional)", "Chi phí sửa (tùy chọn)"), text: $cost).keyboardType(.numberPad)
            MCSaveButton(title: t("Resolve issue", "Hoàn tất xử lý"), command: command)
        }
    }
}

struct MCIssueHistory: View {
    @Environment(LibraryStore.self) private var store
    @State private var search = ""
    var body: some View {
        List {
            if store.reports.isEmpty { Text(t("No reports", "Chưa có báo cáo")) }
            ForEach(store.reports.filter {
                search.isEmpty || ($0.copyId + " " + $0.reason).localizedCaseInsensitiveContains(search)
            }) { issue in
                VStack(alignment: .leading, spacing: 5) {
                    Text(issue.copyId + " · " + issue.state.rawValue).font(.headline)
                    Text(issue.reason)
                    if let text = issue.resolution { Text(text).foregroundStyle(.secondary) }
                    if let cost = issue.repairCost { Text(Int(cost).vnd) }
                }
            }
        }
        .navigationTitle(t("Repair history", "Lịch sử xử lý"))
        .searchable(text: $search, prompt: t("Copy ID or reason", "Mã cuốn hoặc lý do"))
    }
}
