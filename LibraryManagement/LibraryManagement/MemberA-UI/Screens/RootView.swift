import SwiftUI

/// Cổng vào app. Chưa đăng nhập thì hiện Login, đăng nhập rồi thì vào trang theo role.
struct RootView: View {
    @State private var store: LibraryStore
    @State private var router = Router()

    /// Không truyền backend thì app chạy bằng dữ liệu mẫu.
    init(backend: (any LibraryBackend)? = nil) {
        _store = State(initialValue: LibraryStore(backend: backend))
    }

    var body: some View {
        let role = store.me?.role ?? .borrower
        let isDark = Look.shared.isDark || role == .admin

        ZStack {
            Ground(role: role)
            if store.me == nil {
                LoginView().transition(.opacity)
            } else {
                RoleView(role: role).transition(.opacity)
            }
            FlyingBook()
            DialogLayer()
            ToastLayer()
            if router.showsRequestSent { RequestSentView().transition(.opacity) }
            if router.isLoading { LoadingView().transition(.opacity) }
        }
        .disabled(store.saving)
        .overlay {
            if store.saving {
                ProgressView(t("Saving…", "Đang lưu…"))
                    .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .sheet(item: $router.management) { panel in
            MCManagementView(panel: panel).environment(store).environment(router).tint(Color.blue)
        }
        .environment(\.colorScheme, isDark ? .dark : .light)
        .environment(store)
        .environment(router)
        .tint(Palette.sun)
        .preferredColorScheme(isDark ? .dark : .light)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .task {
            guard !prefersCalm else { return }
            await BoilClock.shared.run()
        }
        .onChange(of: router.tab) { Task { await store.refresh() } }
        .onChange(of: store.problem?.id) { showProblem() }
    }

    private func showProblem() {
        guard let problem = store.problem else { return }
        store.closeProblem()
        router.toast = nil
        var actions = [DialogAction.cancel(t("Close", "Đóng"))]
        if let retry = problem.retry {
            actions.insert(DialogAction(title: t("Try again", "Thử lại"), fill: .sun, perform: retry.perform), at: 0)
        }
        router.ask("kid-sad", t("Check this action", "Kiểm tra thao tác"), problem.message, actions)
    }
}

/// Trang của từng vai trò và thanh tab ở dưới.
struct RoleView: View {
    let role: AppRole
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        ZStack {
            page.id(router.tab)
            if let book = router.openBook {
                BookDetailView(book: book).id(book.id)
            }
            VStack {
                Spacer()
                CrayonTabBar(tabs: tabs, role: role)
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .allowsHitTesting(router.leaving == nil)
    }

    @ViewBuilder
    private var page: some View {
        switch role {
        case .borrower:
            switch router.tab {
            case 0: CatalogView()
            case 1: BasketView()
            case 2: MyLoansView()
            default: SettingsView()
            }
        case .staff:
            switch router.tab {
            case 0: RequestsView()
            case 1: HandOverView()
            case 2: StaffLoansView()
            case 3: InventoryView()
            default: SettingsView()
            }
        case .admin:
            switch router.tab {
            case 0: DashboardView()
            case 1: ManageBooksView()
            default: SettingsView()
            }
        }
    }

    private var tabs: [CrayonTab] {
        let settings = t("Settings", "Cài đặt")
        switch role {
        case .borrower:
            return [CrayonTab(id: 0, title: t("Catalog", "Kệ sách"), drawing: "d-book"),
                    CrayonTab(id: 1, title: t("Basket", "Giỏ sách"), drawing: "d-basket", badge: store.basket.count),
                    CrayonTab(id: 2, title: t("My Loans", "Sách của tôi"), drawing: "d-clock"),
                    CrayonTab(id: 3, title: settings, drawing: "d-gear")]
        case .staff:
            return [CrayonTab(id: 0, title: t("Requests", "Yêu cầu"), drawing: "d-letter",
                              badge: store.newRequests.count + store.paymentsToConfirm.count),
                    CrayonTab(id: 1, title: t("Hand over", "Giao sách"), drawing: "d-basket",
                              badge: store.approvedRequests.count),
                    CrayonTab(id: 2, title: t("Loans", "Đang mượn"), drawing: "d-arrows"),
                    CrayonTab(id: 3, title: t("Inventory", "Kho sách"), drawing: "d-box"),
                    CrayonTab(id: 4, title: settings, drawing: "d-gear")]
        case .admin:
            return [CrayonTab(id: 0, title: t("Dashboard", "Tổng quan"), drawing: "d-bubbles"),
                    CrayonTab(id: 1, title: t("Books", "Sách"), drawing: "d-book"),
                    CrayonTab(id: 2, title: settings, drawing: "d-gear")]
        }
    }
}

/// Nền màu và phong cảnh vẽ tay ở đáy màn hình.
private struct Ground: View {
    let role: AppRole
    @Environment(Router.self) private var router

    private var scene: String {
        switch role {
        case .borrower: "hills"
        case .staff: "boxes"
        case .admin: "board"
        }
    }

    var body: some View {
        let isDark = Look.shared.isDark
        GeometryReader { geometry in
            let width = max(440, geometry.size.width * 1.04)
            ZStack(alignment: .bottom) {
                Palette.ground(role, isDark: isDark)
                Drawing(scene, width, width * 0.523)
                    .colorMultiply(isDark ? Color(hex: 0x6B6B6B) : .white)
                    .offset(x: CGFloat(2 - router.shelfIndex) * 7, y: role == .admin ? 6 : 58)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottom)
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

#Preview { RootView() }
