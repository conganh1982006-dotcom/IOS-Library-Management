import SwiftUI
import UIKit

/// Hiện hộp thoại mà Router đang giữ, phủ lên cả thanh tab.
struct DialogLayer: View {
    @Environment(Router.self) private var router

    var body: some View {
        ZStack {
            if let dialog = router.dialog {
                Color(hex: 0x1D1630).opacity(0.65).ignoresSafeArea().transition(.opacity)
                GeometryReader { geometry in
                    ScrollView {
                        content(dialog.kind)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 28)
                            .frame(minHeight: geometry.size.height)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.interactively)
                }
                .id(dialog.id)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: router.dialog?.id)
    }

    @ViewBuilder
    private func content(_ kind: AppDialog.Kind) -> some View {
        switch kind {
        case .question(let icon, let title, let message, let actions):
            DialogCard(icon: icon, title: title, message: message) {
                ForEach(actions) { action in
                    CrayonButton(action.title, action.fill) {
                        router.dialog = nil
                        action.perform()
                    }
                }
            }
        case .reject(let request): RejectDialog(request: request)
        case .remind(let person): RemindDialog(person: person)
        case .chooseCopies(let request): ChooseCopiesDialog(request: request)
        case .damage(let subject, let save): DamageDialog(subject: subject, save: save)
        case .clearDebt(let person): ClearDebtDialog(person: person)
        case .pay(let fine): PayDialog(fine: fine)
        case .editBook(let book): BookFormDialog(book: book)
        }
    }
}

/// Khung hộp thoại: rơi từ trên xuống, có hình, tiêu đề, lời nhắn và phần nút.
struct DialogCard<Content: View>: View {
    var icon: String?
    let title: String
    var message = ""
    @ViewBuilder var content: Content
    @State private var hasLanded = prefersCalm

    var body: some View {
        VStack(spacing: 12) {
            if let icon { Drawing(icon, 64) }
            Text(title).font(LibraryFont.title(24)).accessibilityAddTraits(.isHeader)
            if !message.isEmpty {
                Text(message).font(LibraryFont.body()).padding(.bottom, 4)
            }
            content
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
        .crayonBox(.dialog)
        .frame(maxWidth: 420)
        .offset(y: hasLanded ? 0 : -240)
        .rotationEffect(.degrees(hasLanded ? 0 : -7))
        .onAppear { withAnimation(.hop) { hasLanded = true } }
        .accessibilityAddTraits(.isModal)
    }
}

/// Dòng thông báo ngắn, tự biến mất sau 2,4 giây.
struct ToastLayer: View {
    @Environment(Router.self) private var router

    var body: some View {
        VStack {
            Spacer()
            if let toast = router.toast {
                Text(toast)
                    .font(LibraryFont.hand())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Palette.paper)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(Palette.night, in: .rect(cornerRadius: 16))
                    .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: 0xC9BEE6), lineWidth: 1.5) }
                    .padding(.horizontal, 30)
                    .padding(.bottom, Palette.tabBarHeight + 20)
                    .transition(.offset(y: 40).combined(with: .opacity))
                    .task(id: toast) {
                        UIAccessibility.post(notification: .announcement, argument: toast)
                        try? await Task.sleep(for: .seconds(2.4))
                        if !Task.isCancelled { withAnimation { router.toast = nil } }
                    }
            }
        }
        .allowsHitTesting(false)
    }
}
