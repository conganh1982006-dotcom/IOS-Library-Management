import SwiftUI
import UIKit

/// Chỉ tài khoản mới chọn tạo thẻ. Quyền luôn lấy từ Firestore.
struct LoginView: View {
    private enum Mode { case login, create, finish }
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var mode = Mode.login
    @State private var email = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var name = ""
    @State private var problem: SignInProblem?
    @State private var notice: String?
    @State private var emailShakes = 0
    @State private var passwordShakes = 0

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var credentialsReady: Bool {
        !router.isLoading && email.contains("@") && password.count >= 6
    }
    private var ready: Bool {
        guard credentialsReady else { return false }
        switch mode {
        case .login: return true
        case .create: return password == confirm && !cleanName.isEmpty && cleanName.unicodeScalars.count <= 80
        case .finish: return !cleanName.isEmpty && cleanName.unicodeScalars.count <= 80
        }
    }
    private var buttonTitle: String {
        switch mode {
        case .login: t("Sign In", "Đăng nhập")
        case .create: t("Send verification email", "Gửi email xác minh")
        case .finish: t("Activate reader card", "Hoàn tất thẻ bạn đọc")
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                if mode != .login {
                    CrayonField(prompt: t("Full name", "Họ và tên"), text: $name)
                        .textContentType(.name)
                }
                CrayonField(prompt: "Email", text: $email, kind: .email)
                    .shakes(emailShakes)
                    .rises(2)
                CrayonField(prompt: t("Password", "Mật khẩu"), text: $password, kind: .password)
                    .textContentType(mode == .create ? .newPassword : .password)
                    .shakes(passwordShakes)
                    .rises(3)
                if mode == .create {
                    CrayonField(prompt: t("Confirm password", "Nhập lại mật khẩu"), text: $confirm, kind: .password)
                        .textContentType(.newPassword)
                }
                feedback
                CrayonButton(buttonTitle) { submit() }
                    .disabled(!ready)
                    .rises(4)
                if store.isConnected {
                    if mode == .finish {
                        CrayonButton(t("Resend link", "Gửi lại liên kết"), .sky, isSmall: true) {
                            submit(resending: true)
                        }
                        .disabled(!credentialsReady)
                    }
                    CrayonButton(mode == .login
                                 ? t("Create reader account", "Tạo tài khoản bạn đọc")
                                 : t("Back to sign in", "Quay lại đăng nhập"), .paper, isSmall: true) {
                        mode = mode == .login ? .create : .login
                        password = ""
                        confirm = ""
                        name = ""
                        problem = nil
                        notice = nil
                    }
                }
            }
            .padding(.horizontal, Palette.margin)
            .padding(.bottom, 40)
        }
        .disabled(router.isLoading)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: email) { problem = nil; notice = nil }
        .onChange(of: password) { problem = nil }
        .onChange(of: name) { problem = nil }
        .onSubmit { submit() }
    }

    @ViewBuilder private var header: some View {
        if mode == .login {
            DoodleWheel().rises(0)
            VStack(spacing: 6) {
                HoppingText("Library", size: 54, colors: [0xE8573B, 0xC97A00, 0x3C8F46, 0x2C86BD, 0x7D59C4, 0xD14D7E]
                    .map { Color(hex: $0) })
                Text(t("Pick a book, start a story", "Chọn sách, mở chuyện"))
                    .font(LibraryFont.hand(18))
                    .foregroundStyle(Palette.soft)
            }
            .padding(.bottom, 6)
            .rises(1)
        } else {
            Drawing(mode == .create ? "d-book" : "d-letter", 70)
                .padding(.top, 24)
            Text(mode == .create ? t("Reader sign-up", "Đăng ký bạn đọc")
                                 : t("Your reader card", "Thẻ bạn đọc"))
                .font(LibraryFont.title(27))
                .multilineTextAlignment(.center)
            Text(mode == .create
                 ? t("Use an email you can check and a password of at least 6 characters.",
                     "Dùng email bạn mở được và mật khẩu ít nhất 6 ký tự.")
                 : t("Verify the link in your email, then confirm your name and password here.",
                     "Mở liên kết trong email, rồi xác nhận họ tên và mật khẩu tại đây."))
                .font(LibraryFont.body())
                .multilineTextAlignment(.center)
        }
    }

    private var hint: String? {
        if let problem { return problem.text }
        if mode != .login && cleanName.unicodeScalars.count > 80 {
            return t("Name must be 80 characters or fewer.", "Họ tên tối đa 80 ký tự.")
        }
        if mode == .create && !confirm.isEmpty && password != confirm {
            return t("Passwords do not match.", "Mật khẩu nhập lại chưa khớp.")
        }
        return nil
    }

    @ViewBuilder private var feedback: some View {
        if let hint {
            Text(hint).foregroundStyle(Palette.tone(.bad))
                .multilineTextAlignment(.center).font(LibraryFont.bold(15))
        } else if let notice {
            Text(notice).foregroundStyle(Palette.tone(.ok))
                .multilineTextAlignment(.center).font(LibraryFont.bold(15))
        }
    }

    private func submit(resending: Bool = false) {
        guard resending ? (mode == .finish && credentialsReady) : ready else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        router.reset()
        problem = nil
        notice = nil
        let creating = mode == .create
        router.isLoading = true
        Task {
            defer { router.isLoading = false }
            if creating || resending {
                if let error = await store.requestVerification(email: email, password: password, createNew: creating) {
                    show(error)
                    return
                }
                password = ""
                confirm = ""
                mode = .finish
                notice = t("Link sent. Check your inbox or spam folder.",
                           "Đã gửi liên kết. Kiểm tra hộp thư đến hoặc thư rác.")
            } else if let error = await store.signIn(email: email, password: password,
                                                     newBorrowerName: mode == .finish ? cleanName : nil) {
                show(error)
            }
        }
    }

    private func show(_ result: SignInProblem) {
        problem = result
        switch result {
        case .setupRequired, .verifyEmail: mode = .finish
        case .unknownEmail: emailShakes += 1
        case .wrongPassword: passwordShakes += 1
        default:
            emailShakes += 1
            passwordShakes += 1
        }
    }
}

/// Vòng hình vẽ quay chậm quanh bạn nhỏ đang đọc sách.
private struct DoodleWheel: View {
    private let doodles = ["sun", "fish", "star", "plane", "apple", "cat", "rainbow", "rocket", "flower", "pencil"]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: prefersCalm)) { timeline in
            let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60) * 6
            ZStack {
                ForEach(doodles.indices, id: \.self) { index in
                    let angle = Double(index) * 36 + (prefersCalm ? 0 : turn)
                    Drawing("d-" + doodles[index], 60)
                        .rotationEffect(.degrees(-angle))
                        .offset(y: -164)
                        .rotationEffect(.degrees(angle))
                }
            }
        }
        .frame(width: 390, height: 390)
        .offset(y: 5)
        .overlay(alignment: .top) {
            Drawing("kid", 250, 234).sways(lift: 3, tilt: 0.8).padding(.top, 76)
        }
        .frame(height: 318, alignment: .top)
        .mask {
            LinearGradient(colors: [.black, .black, .black, .black, .clear], startPoint: .top, endPoint: .bottom)
                .padding(.horizontal, -Palette.margin)
        }
        .frame(minWidth: 0, maxWidth: .infinity)     // vòng tròn rộng hơn lề một chút, không đẩy trang rộng ra
        .accessibilityHidden(true)
    }
}

// MARK: - Đang tải, mất kết nối

struct LoadingView: View {
    @State private var progress: CGFloat = 0

    var body: some View {
        VStack(spacing: 14) {
            ZStack(alignment: .leading) {
                squiggle
                    .trim(from: 0, to: progress)
                    .stroke(Color(hex: 0xFF7F66), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .frame(width: 300, height: 90)
                Drawing("d-pencil", 64).offset(x: -10 + progress * 276, y: -18)
            }
            .frame(width: 300, height: 100)
            Text(t("Opening the library...", "Đang mở thư viện..."))
                .font(LibraryFont.title(25))
                .foregroundStyle(Palette.ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Palette.ground(.borrower, isDark: Look.shared.isDark).ignoresSafeArea() }
        .onAppear { withAnimation(.easeInOut(duration: 1.1)) { progress = 1 } }
    }

    private var squiggle: Path {
        Path { path in
            path.move(to: CGPoint(x: 10, y: 60))
            for index in 0..<7 {
                let start = 10 + CGFloat(index) * 40
                path.addQuadCurve(to: CGPoint(x: start + 40, y: 60),
                                  control: CGPoint(x: start + 20, y: index.isMultiple(of: 2) ? 16 : 104))
            }
        }
    }
}

/// Dành cho lúc nối Firebase: hiện trang này khi tải sách bị lỗi, `retry` thì tải lại.
struct NoConnectionView: View {
    let retry: () -> Void

    var body: some View {
        EmptyPage(drawing: "kid-sad", title: t("No connection", "Mất kết nối"),
                  message: t("We could not load the books.\nCheck your connection and try again.",
                             "Chưa tải được sách.\nKiểm tra mạng rồi thử lại nhé."),
                  width: 170, height: 178) {
            CrayonButton(t("Try again", "Thử lại"), action: retry)
        }
        .frame(maxHeight: .infinity)
        .background { Palette.ground(.borrower, isDark: Look.shared.isDark).ignoresSafeArea() }
    }
}

#Preview("No connection") { NoConnectionView {} }
