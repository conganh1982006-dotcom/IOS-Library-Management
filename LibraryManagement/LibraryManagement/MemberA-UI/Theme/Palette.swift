import SwiftUI
import CoreText

/// Màu chữ nằm trong Resources/LibraryArt.xcassets và có sẵn bản sáng, bản tối.
/// SwiftUI tự chọn theo colorScheme: trên nền tối chữ thành màu kem.
enum Palette {
    static let ink = Color("ink")
    static let soft = Color("inkSoft")

    static func tone(_ tone: Tone) -> Color {
        switch tone {
        case .ok: Color("toneOK")
        case .warn: Color("toneWarn")
        case .bad: Color("toneBad")
        }
    }

    static let sun = Color(hex: 0xFFC83D)
    static let night = Color(hex: 0x3B2E4A)
    static let paper = Color(hex: 0xFFFDF6)

    /// Nền của từng vai trò: giấy kem, xanh nhạt, bảng phấn.
    static func ground(_ role: AppRole, isDark: Bool) -> Color {
        switch role {
        case .borrower: Color(hex: isDark ? 0x231E38 : 0xFFF7E3)
        case .staff: Color(hex: isDark ? 0x1A2A3F : 0xD9F0FC)
        case .admin: Color(hex: isDark ? 0x15352B : 0x2C6B55)
        }
    }

    static let margin: CGFloat = 22
    static let tabBarHeight: CGFloat = 72
}

/// Màu tô bên trong một ô vẽ sáp.
enum CrayonFill: Hashable {
    case paper, dialog, sun, approve, reject, sky, leaf, butter, off, plank, bar(AppRole), hex(UInt32)

    func hex(isDark: Bool) -> UInt32 {
        switch self {
        case .paper: isDark ? 0x3B3455 : 0xFFFDF6
        case .dialog: isDark ? 0x2B2542 : 0xFFF7E3
        case .plank: isDark ? 0x7A5635 : 0xE3AE6B
        case .bar(.admin): isDark ? 0x10291F : 0x1F5142
        case .bar: isDark ? 0x3B3455 : 0xFFFDF6
        case .sun: 0xFFC83D
        case .approve: 0xA8DDAB
        case .reject: 0xFFC5B8
        case .sky: 0xCDEBFB
        case .leaf: 0xBFE6C1
        case .butter: 0xFFE08A
        case .off: 0xE9E2EE
        case .hex(let value): value
        }
    }

    /// Màu đậm thì chữ bên trong phải sáng.
    static func isDeep(_ hex: UInt32) -> Bool {
        let red = Double((hex >> 16) & 0xFF), green = Double((hex >> 8) & 0xFF), blue = Double(hex & 0xFF)
        return red * 0.3 + green * 0.59 + blue * 0.11 < 120
    }
}

extension Color {
    /// Color(hex: 0xFFC83D)
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - Font

/// Chữ viết tay cho tiêu đề và nút, chữ tròn dễ đọc cho phần còn lại.
/// Nguồn gốc và giấy phép: Resources/Fonts/OFL.txt
enum LibraryFont {
    static func title(_ size: CGFloat) -> Font { custom("LibraryHand-ExtraBold", size, .title) }
    static func hand(_ size: CGFloat = 15) -> Font { custom("LibraryHand-Bold", size, .body) }
    static func body(_ size: CGFloat = 16) -> Font { custom("LibraryText-Medium", size, .body) }
    static func bold(_ size: CGFloat = 16) -> Font { custom("LibraryText-Bold", size, .body) }
    static func heavy(_ size: CGFloat = 16) -> Font { custom("LibraryText-ExtraBold", size, .body) }
    static func cover(_ size: CGFloat) -> Font {
        _ = registerOnce
        return .custom("LibraryCover-Bold", fixedSize: size)
    }

    private static func custom(_ name: String, _ size: CGFloat, _ style: Font.TextStyle) -> Font {
        _ = registerOnce
        return .custom(name, size: size, relativeTo: style)
    }

    // static let chỉ chạy đúng 1 lần, nên không cần khai báo font trong Info.plist.
    private static let registerOnce: Void = {
        for name in ["LibraryHand-Bold", "LibraryHand-ExtraBold", "LibraryText-Medium",
                     "LibraryText-Bold", "LibraryText-ExtraBold", "LibraryCover-Bold"] {
            let url = Bundle.main.url(forResource: name, withExtension: "ttf")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
            if let url {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()
}
