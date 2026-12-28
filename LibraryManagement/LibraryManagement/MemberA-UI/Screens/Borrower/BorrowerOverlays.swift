import SwiftUI

/// Bìa sách bay theo đường cong vào tab Basket.
struct FlyingBook: View {
    @Environment(Router.self) private var router

    var body: some View {
        GeometryReader { geometry in
            if let book = router.flyingBook {
                FlyingCover(book: book, area: geometry.size) { router.flyingBook = nil }
                    .id(book.id)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct FlyingCover: View {
    enum Stage { case start, up, basket }
    let book: LibraryBook
    let area: CGSize
    let done: () -> Void
    @State private var stage = Stage.start

    private var spot: CGPoint {
        let basket = CGPoint(x: 14 + (area.width - 28) * 0.375, y: area.height - 48)   // tab thứ 2 trong 4 tab
        return switch stage {
        case .start: CGPoint(x: area.width / 2, y: area.height * 0.32)
        case .up: CGPoint(x: area.width / 2 - 34, y: area.height * 0.24)
        case .basket: basket
        }
    }

    var body: some View {
        CoverView(book: book, width: 200)
            .scaleEffect(stage == .start ? 1 : stage == .up ? 0.68 : 0.08)
            .rotationEffect(.degrees(stage == .start ? 0 : stage == .up ? -14 : 60))
            .position(spot)
            .task {
                if !prefersCalm {
                    withAnimation(.easeOut(duration: 0.28)) { stage = .up }
                    try? await Task.sleep(for: .milliseconds(270))
                    withAnimation(.easeIn(duration: 0.45)) { stage = .basket }
                    try? await Task.sleep(for: .milliseconds(450))
                }
                done()
            }
    }
}

/// Gửi yêu cầu xong: máy bay giấy bay qua bầu trời, mã mượn sách hiện thật to.
struct RequestSentView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var leg = 0
    @State private var showsMessage = false

    private let route: [(x: CGFloat, y: CGFloat, turn: Double)] = [(-120, 480, 0), (80, 390, -14), (130, 290, -30), (560, 40, -10)]

    var body: some View {
        let isDark = Look.shared.isDark
        ZStack(alignment: .topLeading) {
            Color(hex: isDark ? 0x28406B : 0x7CC8F0).ignoresSafeArea()
            Drawing("d-cloud", 116).sways().offset(x: 24, y: 40)
            Drawing("d-cloud", 84).sways(seconds: 2.1).offset(x: 290, y: 150)
            Drawing("d-sun", 88).sways(seconds: 1.4).offset(x: 260, y: 16)
            Drawing("d-plane", 120)
                .rotationEffect(.degrees(route[leg].turn))
                .offset(x: route[leg].x, y: route[leg].y)
            if showsMessage { message.transition(.offset(y: 32).combined(with: .opacity)) }
        }
        .environment(\.colorScheme, isDark ? .dark : .light)
        .task {
            if !prefersCalm {
                for (next, seconds) in [(1, 0.8), (2, 0.4), (3, 0.7)] {
                    withAnimation(.easeInOut(duration: seconds)) { leg = next }
                    if next == 3 { withAnimation(.hop) { showsMessage = true } }
                    try? await Task.sleep(for: .seconds(seconds))
                }
            }
            showsMessage = true
        }
    }

    private var message: some View {
        VStack(spacing: 8) {
            Spacer()
            HoppingText(t("Request sent!", "Đã gửi yêu cầu!"), size: 34)
            Text(t("Read your ID to the staff at the desk:", "Đọc mã này cho nhân viên ở quầy:"))
                .font(LibraryFont.bold())
            Text(store.myID).font(LibraryFont.heavy(52)).tracking(4)
                .lineLimit(1).minimumScaleFactor(0.4)
            CrayonButton(t("See my loans", "Xem sách của tôi")) {
                router.go(to: 2)
                withAnimation { router.showsRequestSent = false }
            }
            .padding(.top, 10)
            Spacer()
        }
        .foregroundStyle(Palette.ink)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, 180)
    }
}
