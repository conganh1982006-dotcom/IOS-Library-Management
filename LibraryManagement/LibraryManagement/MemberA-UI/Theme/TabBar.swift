import SwiftUI

struct CrayonTab: Identifiable {
    let id: Int
    let title: String
    let drawing: String
    var badge = 0
}

/// Thanh tab vẽ tay, nằm nổi ở đáy màn hình.
struct CrayonTabBar: View {
    let tabs: [CrayonTab]
    let role: AppRole
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                button(tab)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: Palette.tabBarHeight)
        .crayonBox(.bar(role))
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private func button(_ tab: CrayonTab) -> some View {
        let isOn = tab.id == router.tab
        return Button {
            router.go(to: tab.id)
        } label: {
            VStack(spacing: 2) {
                Drawing(tab.drawing, 34)
                    .saturation(isOn ? 1 : 0.3)
                    .opacity(isOn ? 1 : 0.6)
                    .scaleEffect(isOn ? 1.2 : 1)
                    .rotationEffect(.degrees(isOn ? -5 : 0))
                    .offset(y: isOn ? -5 : 0)
                Text(tab.title)
                    .font(LibraryFont.hand(tabs.count > 4 ? 12 : 13))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(isOn ? Palette.ink : Palette.soft)
                Capsule()
                    .fill(isOn ? Palette.sun : .clear)
                    .frame(width: 34, height: 3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) { badge(tab.badge) }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(tab.badge > 0 ? "\(tab.title), \(tab.badge)" : tab.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private func badge(_ count: Int) -> some View {
        if count > 0 {
            Text("\(count)")
                .font(LibraryFont.title(13))
                .foregroundStyle(.white)
                .frame(minWidth: 22, minHeight: 22)
                .background(Color(hex: 0xC23B22), in: .capsule)
                .offset(x: 20, y: 3)
                .transition(.scale)
        }
    }
}
