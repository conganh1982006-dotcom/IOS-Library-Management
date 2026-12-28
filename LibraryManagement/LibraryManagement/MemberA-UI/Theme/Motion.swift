import SwiftUI
import UIKit

extension Animation {
    /// Bật nhẹ như lò xo, dùng cho gần hết chuyển động trong app.
    static let hop = Animation.spring(duration: 0.5, bounce: 0.35)
}

/// Máy đang bật Reduce Motion (Settings > Accessibility) hay không.
var prefersCalm: Bool { UIAccessibility.isReduceMotionEnabled }

/// Từng phần của trang nhô lên lần lượt.
private struct Rises: ViewModifier {
    let order: Int
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || prefersCalm ? 0 : 32)
            .rotationEffect(.degrees(isShown || prefersCalm ? 0 : -1.2))
            .onAppear {
                withAnimation(.hop.delay(Double(min(order, 8)) * 0.055)) { isShown = true }
            }
    }
}

/// Đung đưa mãi mãi: hình trong trang trống, bạn nhỏ, bong bóng.
private struct Sways: ViewModifier {
    let lift: CGFloat
    let tilt: Double
    let seconds: Double

    func body(content: Content) -> some View {
        if prefersCalm {
            content
        } else {
            content.phaseAnimator([false, true]) { view, isUp in
                view
                    .offset(y: isUp ? -lift : 0)
                    .rotationEffect(.degrees(isUp ? tilt : 0), anchor: .bottom)
            } animation: { _ in
                .easeInOut(duration: seconds)
            }
        }
    }
}

/// Con dấu đóng xuống thẻ, thẻ trượt đi. Router lo phần thời gian.
private struct Departs: ViewModifier {
    let id: AnyHashable
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        let isMine = router.leaving?.id == id
        let isGone = isMine && router.leaving?.isSliding == true
        content
            .overlay {
                if isMine, let stamp = router.leaving?.stamp {
                    Drawing(stamp, 110).transition(.scale(scale: 3).combined(with: .opacity))
                }
            }
            .offset(x: isGone ? 460 : 0)
            .rotationEffect(.degrees(isGone ? 10 : 0))
            .opacity(isGone ? 0 : 1)
    }
}

/// Lắc ngang khi nhập sai: tăng `trigger` là lắc.
private struct Shakes: ViewModifier {
    let trigger: Int
    @State private var shift: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: shift)
            .onChange(of: trigger) {
                guard !prefersCalm else { return }
                Task {
                    for x: CGFloat in [-9, 9, -9, 9, 0] {
                        withAnimation(.easeInOut(duration: 0.08)) { shift = x }
                        try? await Task.sleep(for: .milliseconds(80))
                    }
                }
            }
    }
}

extension View {
    func rises(_ order: Int) -> some View { modifier(Rises(order: order)) }
    func sways(lift: CGFloat = 8, tilt: Double = 3, seconds: Double = 1.7) -> some View {
        modifier(Sways(lift: lift, tilt: tilt, seconds: seconds))
    }
    func departs(_ id: some Hashable) -> some View { modifier(Departs(id: AnyHashable(id))) }
    func shakes(_ trigger: Int) -> some View { modifier(Shakes(trigger: trigger)) }
}

/// Tiêu đề có từng chữ cái nhảy vào.
struct HoppingText: View {
    let text: String
    let size: CGFloat
    var colors: [Color] = []
    @State private var isShown = false

    init(_ text: String, size: CGFloat, colors: [Color] = []) {
        self.text = text
        self.size = size
        self.colors = colors
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { index, letter in
                Text(String(letter))
                    .font(LibraryFont.title(size))
                    .foregroundStyle(colors.isEmpty ? Palette.ink : colors[index % colors.count])
                    .scaleEffect(isShown || prefersCalm ? 1 : 0.5)
                    .rotationEffect(.degrees(isShown || prefersCalm ? 0 : -18))
                    .offset(y: isShown || prefersCalm ? 0 : 16)
                    .opacity(isShown ? 1 : 0)
                    .animation(.hop.delay(Double(index) * 0.028), value: isShown)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
        .onAppear { isShown = true }
    }
}
