import SwiftUI

/// Sáu hình tròn, mỗi hình mở ra một trang chi tiết.
struct DashboardView: View {
    enum Page: Int, CaseIterable, Identifiable {
        case copies, loans, overdue, debts, repairs, requests
        var id: Int { rawValue }
    }

    @State private var page: Page?

    var body: some View {
        switch page {
        case nil: BubbleBoard { page = $0 }
        case .copies: AllCopiesPage(back: goBack)
        case .loans: OnLoanPage(back: goBack)
        case .overdue: OverduePage(back: goBack)
        case .debts: DebtsPage(back: goBack)
        case .repairs: RepairsPage(back: goBack)
        case .requests: WaitingPage(back: goBack)
        }
    }

    private func goBack() { page = nil }
}

private struct BubbleBoard: View {
    let open: (DashboardView.Page) -> Void
    @Environment(LibraryStore.self) private var store

    var body: some View {
        LibraryPage(title: t("Dashboard", "Tổng quan")) {
            ZStack(alignment: .topLeading) {
                ForEach(DashboardView.Page.allCases) { page in
                    let place = place(of: page)
                    Bubble(facts: facts(of: page), size: place.size, fill: place.fill, order: page.rawValue) { open(page) }
                        .offset(x: place.x, y: place.y)
                }
            }
            .frame(width: 362, height: 552, alignment: .topLeading)
            .frame(minWidth: 0, maxWidth: .infinity)
        }
    }

    private func place(of page: DashboardView.Page) -> (size: CGFloat, x: CGFloat, y: CGFloat, fill: CrayonFill) {
        switch page {
        case .copies: (178, 0, 0, .hex(0x7CC8F0))
        case .loans: (160, 190, 26, .sun)
        case .overdue: (158, 16, 188, .hex(0xFFB3C7))
        case .debts: (178, 184, 198, .hex(0xFF9C85))
        case .repairs: (158, 0, 356, .hex(0x8FD493))
        case .requests: (158, 184, 386, .hex(0xC9B2F2))
        }
    }

    private func people(_ count: Int) -> String {
        t("\(count) \(count == 1 ? "person" : "people")", "\(count) người")
    }

    private func facts(of page: DashboardView.Page) -> Bubble.Facts {
        switch page {
        case .copies:
            let free = store.count(.available)
            return .init(number: store.copies.count, label: t("copies", "cuốn sách"),
                         detail: t("\(free) on the shelf", "\(free) cuốn trên kệ"))
        case .loans:
            return .init(number: store.loans.count, label: t("on loan", "đang mượn"),
                         detail: people(Set(store.loans.map(\.personID)).count))
        case .overdue:
            let days = store.lateLoans.map { -$0.daysLeft }.max() ?? 0
            return .init(number: store.lateLoans.count, label: t("overdue", "trễ hạn"),
                         detail: days > 0 ? t("up to \(days) days", "lâu nhất \(days) ngày") : "")
        case .debts:
            let debtors = store.peopleWithDebt
            return .init(number: debtors.reduce(0) { $0 + store.settledDebt(of: $1.id) }, isMoney: true,
                         label: t("unpaid", "chưa trả"), detail: people(debtors.count))
        case .repairs:
            let count = store.count(.underRepair)
            return .init(number: store.copiesToFix.count, label: t("to fix", "cần sửa"),
                         detail: t("\(count) in repair", "\(count) đang sửa"))
        case .requests:
            let books = store.newRequests.reduce(0) { $0 + $1.bookIDs.count }
            return .init(number: store.newRequests.count, label: t("requests", "yêu cầu"),
                         detail: t("\(books) books asked", "xin \(books) cuốn"))
        }
    }
}

private struct Bubble: View {
    struct Facts {
        let number: Int
        var isMoney = false
        let label: String
        let detail: String
    }

    let facts: Facts
    let size: CGFloat
    let fill: CrayonFill
    let order: Int
    let action: () -> Void
    @State private var isShown = false
    @State private var counted = 0

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(facts.isMoney ? counted.vnd : "\(counted)")
                    .font(LibraryFont.title(facts.isMoney ? 27 : 44))
                Text(facts.label).font(LibraryFont.title(17))
                Text(facts.detail).font(LibraryFont.bold(13))
                Text(t("View", "Xem"))
                    .font(LibraryFont.title(14))
                    .foregroundStyle(Palette.paper)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 28)
                    .background(Palette.night, in: .capsule)
                    .padding(.top, 4)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 10)
            .frame(width: size, height: size)
            .crayonBox(fill, isRound: true)
            .contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        .sways(lift: 5, tilt: 0, seconds: 2.4 + Double(order) * 0.17)
        .scaleEffect(isShown || prefersCalm ? 1 : 0.01)
        .opacity(isShown ? 1 : 0)
        .animation(.hop.delay(Double(order) * 0.07), value: isShown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(facts.isMoney ? facts.number.vnd : "\(facts.number)") \(facts.label), \(facts.detail)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
        .onAppear { isShown = true }
        .task { await countUp() }
    }

    /// Số chạy từ 0 lên trong khoảng 0,8 giây.
    private func countUp() async {
        if !prefersCalm {
            for step in 1..<20 {
                let part = Double(step) / 20
                counted = Int(Double(facts.number) * (1 - pow(1 - part, 3)))
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
        counted = facts.number
    }
}
