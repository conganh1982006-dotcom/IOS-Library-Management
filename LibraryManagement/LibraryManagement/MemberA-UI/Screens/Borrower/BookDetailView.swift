import SwiftUI

/// Trang chi tiết: màu loang ra, bìa sách bay lên, tờ giấy xé trượt từ dưới lên.
struct BookDetailView: View {
    let book: LibraryBook
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var isOpen = false
    @State private var isCheering = false

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
            ZStack(alignment: .top) {
                Color(hex: book.tint)
                    .colorMultiply(Look.shared.isDark ? Color(hex: 0x737373) : .white)
                    .clipShape(.circle)
                    .frame(width: height * 2.4, height: height * 2.4)
                    .scaleEffect(isOpen ? 1 : 0.001)
                    .position(x: geometry.size.width / 2, y: height * 0.3)

                CoverView(book: book, width: 196)
                    .shadow(color: .black.opacity(0.3), radius: 13, y: 14)
                    .rotationEffect(.degrees(isOpen ? -2 : 0))
                    .scaleEffect(isOpen ? 1 : 1.04)
                    .offset(y: isOpen ? 78 : 190)
                    .zIndex(2)

                sheet
                    .frame(height: max(0, height - 376))
                    .offset(y: isOpen ? 376 : height + 40)
                    .zIndex(1)

                VStack {
                    Spacer()
                    BorrowButton(book: book, onAdded: cheer)
                        .background(alignment: .topTrailing) {
                            Drawing("kid-wave", 118, 124).offset(y: isCheering ? -112 : 60).opacity(isCheering ? 1 : 0)
                        }
                        .padding(.horizontal, Palette.margin)
                        .padding(.bottom, Palette.tabBarHeight + geometry.safeAreaInsets.bottom + 26)
                }
                .offset(y: isOpen ? 0 : 260)
                .zIndex(3)

                RoundButton(symbol: "arrow.left", label: t("Back", "Quay lại"), action: close)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 20)
                    .padding(.top, geometry.safeAreaInsets.top + 6)
                    .opacity(isOpen ? 1 : 0)
                    .zIndex(4)
            }
            .ignoresSafeArea()
        }
        .onAppear { withAnimation(.hop) { isOpen = true } }
    }

    private var sheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(book.title).font(LibraryFont.title(26))
                Text(book.authorIDs.isEmpty ? book.author : store.directory.byline(book.authorIDs, showYears: true)).font(LibraryFont.hand(17)).foregroundStyle(Palette.soft)
                Text(book.shownSummary).font(LibraryFont.body()).lineSpacing(4).padding(.vertical, 6)
                HStack(spacing: 24) {
                    Fact(label: t("Code", "Mã"), value: book.code)
                    Fact(label: t("Shelf", "Kệ"), value: BookCategory.label(book.category))
                    Fact(label: t("Copies", "Số cuốn"), value: copiesText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Palette.margin)
            .padding(.top, 20)
            .padding(.bottom, 220)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(Palette.ink)
        .background {
            TornPaper().fill(Color(hex: CrayonFill.paper.hex(isDark: Look.shared.isDark))).padding(.top, -14)
        }
    }

    private var copiesText: String {
        let free = store.freeCopies(of: book.id).count
        return free > 0 ? "\(free)" : t("None", "Không có")
    }

    private func close() {
        withAnimation(.easeInOut(duration: 0.35)) { isOpen = false }
        Task {
            try? await Task.sleep(for: .milliseconds(330))
            if router.openBook?.id == book.id { router.openBook = nil }
        }
    }

    /// Bạn nhỏ thò lên vẫy tay khi sách vào giỏ.
    private func cheer() {
        guard !prefersCalm else { return }
        Task {
            withAnimation(.hop) { isCheering = true }
            try? await Task.sleep(for: .milliseconds(1300))
            withAnimation(.easeIn(duration: 0.3)) { isCheering = false }
        }
    }
}

/// Tờ giấy có mép trên bị xé.
nonisolated struct TornPaper: Shape {
    func path(in rect: CGRect) -> Path {
        let edge: [(x: CGFloat, y: CGFloat)] = [(0, 16), (18, 9), (40, 15), (66, 7), (92, 14), (121, 8), (150, 16),
                                                (176, 9), (205, 14), (238, 6), (262, 13), (290, 8), (318, 15),
                                                (344, 7), (370, 13), (393, 8)]
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for point in edge {
            path.addLine(to: CGPoint(x: rect.minX + point.x / 393 * rect.width, y: rect.minY + point.y))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
