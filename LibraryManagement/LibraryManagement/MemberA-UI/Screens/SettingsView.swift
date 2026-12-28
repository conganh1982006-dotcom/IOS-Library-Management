import SwiftUI

/// Cài đặt chung cho mọi vai trò. Admin có thêm luật mượn và phí trễ.
struct SettingsView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var look = Look.shared

        LibraryPage(title: t("Settings", "Cài đặt")) {
            if let me = store.me {
                Card(spacing: 4) {
                    PersonLine(person: me)
                    if !me.email.isEmpty { SoftText(me.email) }
                    SoftText(me.role.label)
                }
                .rises(1)
            }
            Card {
                SettingRow(t("Dark mode", "Giao diện tối")) {
                    Toggle(t("Dark mode", "Giao diện tối"), isOn: $look.isDark.animation(.easeInOut))
                        .labelsHidden()
                }
                DashedLine()
                SettingRow(t("Language", "Ngôn ngữ")) {
                    HStack(spacing: 4) {
                        languageButton("English", .english)
                        languageButton("Tiếng Việt", .vietnamese)
                    }
                }
                DashedLine()
                SettingRow(t("Music", "Âm nhạc")) {
                    Toggle(t("Music", "Âm nhạc"), isOn: $look.isMusicOn).labelsHidden()
                }
                DashedLine()
                SettingRow(t("Volume", "Âm lượng")) {
                    Slider(value: $look.volume, in: 0.05...1)
                        .frame(width: 170)
                        .accessibilityLabel(t("Volume", "Âm lượng"))
                }
            }
            .tint(Color(hex: 0x3C8F46))
            .rises(2)
            if store.isConnected {
                CrayonButton(t("Sync appearance", "Đồng bộ giao diện"), .paper, isSmall: true) {
                    store.commit(.preferences(language: look.language == .vietnamese ? "vi" : "en", dark: look.isDark)) {
                        router.say(t("Saved", "Đã lưu"))
                    }
                }
                if store.me?.role == .admin || store.me?.role == .staff {
                    MCOperations()
                }
            }
            if store.me?.role == .admin { RulesCard().rises(3) }
            CrayonButton(t("Sign Out", "Đăng xuất"), .paper) {
                Look.shared.isMusicOn = false
                router.reset()
                withAnimation { store.signOut() }
            }
            .rises(4)
        }
    }

    private func languageButton(_ name: String, _ language: AppLanguage) -> some View {
        let isOn = Look.shared.language == language
        return Button(name) { Look.shared.language = language }
            .font(LibraryFont.hand())
            .foregroundStyle(isOn ? Palette.night : Palette.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(isOn ? Palette.sun : .clear, in: .rect(cornerRadius: 14))
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SettingRow<Control: View>: View {
    let title: String
    let control: Control

    init(_ title: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(LibraryFont.bold())
            Spacer(minLength: 0)
            control
        }
        .frame(minHeight: 44)
    }
}

/// Luật mượn sách. Sửa trên bản nháp, bấm Save mới áp dụng.
private struct RulesCard: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Router.self) private var router
    @State private var draft = LibraryRules()

    var body: some View {
        Card {
            Text(t("Borrowing", "Mượn sách")).font(LibraryFont.title(18))
            stepper(t("Loan period", "Thời gian mượn"), $draft.loanDays, 1...60)
            stepper(t("Renewal", "Gia hạn thêm"), $draft.renewalDays, 1...30)
            DashedLine()
            Text(t("Late fee per day", "Phí trễ mỗi ngày")).font(LibraryFont.title(18))
            stepper(t("First step lasts", "Mức đầu kéo dài"), $draft.firstStepDays, 1...30)
            stepper(t("Fee in first step", "Phí mức đầu"), $draft.firstStepFee, 0...20_000, step: 500, isMoney: true)
            stepper(t("Fee after that", "Phí sau đó"), $draft.laterFee, 0...50_000, step: 500, isMoney: true)
            CrayonButton(t("Save", "Lưu"), isSmall: true) {
                store.savePolicy(draft) { router.say(t("Saved!", "Đã lưu!")) }
            }
            .disabled(draft == store.rules)
        }
        .onAppear { draft = store.rules }
    }

    private func stepper(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>,
                         step: Int = 1, isMoney: Bool = false) -> some View {
        let number = value.wrappedValue
        return SettingRow(title) {
            HStack(spacing: 4) {
                stepButton("minus", t("Less", "Bớt")) { value.wrappedValue = max(range.lowerBound, number - step) }
                Text(isMoney ? number.vnd : t("\(number) \(number == 1 ? "day" : "days")", "\(number) ngày"))
                    .font(LibraryFont.title(16))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 82)
                stepButton("plus", t("More", "Thêm")) { value.wrappedValue = min(range.upperBound, number + step) }
            }
        }
    }

    private func stepButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(Palette.night)
                .frame(width: 44, height: 44)
                .background(Color(hex: 0xCDEBFB), in: .circle)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}
