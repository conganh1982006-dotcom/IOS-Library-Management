import SwiftUI

enum AppLanguage: String { case english, vietnamese }

/// Lựa chọn giao diện của máy này: nền tối, ngôn ngữ, nhạc. Lưu trong UserDefaults.
@Observable
final class Look {
    static let shared = Look()

    var isDark: Bool { didSet { UserDefaults.standard.set(isDark, forKey: "look.dark") } }
    var language: AppLanguage { didSet { UserDefaults.standard.set(language.rawValue, forKey: "look.language") } }
    var volume: Double {
        didSet {
            UserDefaults.standard.set(volume, forKey: "look.volume")
            MusicPlayer.shared.setVolume(volume)
        }
    }
    /// Nhạc luôn tắt khi mở app.
    var isMusicOn = false {
        didSet { isMusicOn ? MusicPlayer.shared.play(volume: volume) : MusicPlayer.shared.stop() }
    }

    private init() {
        let saved = UserDefaults.standard
        isDark = saved.bool(forKey: "look.dark")
        language = AppLanguage(rawValue: saved.string(forKey: "look.language") ?? "") ?? .english
        volume = saved.object(forKey: "look.volume") as? Double ?? 0.4
    }
}

/// Chữ hai ngôn ngữ: t("Borrow", "Mượn"). Đổi ngôn ngữ là màn hình tự vẽ lại.
func t(_ english: String, _ vietnamese: String) -> String {
    Look.shared.language == .vietnamese ? vietnamese : english
}
