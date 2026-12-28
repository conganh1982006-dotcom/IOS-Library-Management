import Foundation

/// Normalize only for matching. Keep the administrator's case and Vietnamese accents on display.
nonisolated enum CategoryName {
    static let translations = [
        "Computing": "Máy tính", "Space": "Vũ trụ", "Physics": "Vật lý", "Maths": "Toán",
        "Theoretical Physics": "Vật lý lý thuyết", "Applied Mathematics": "Toán ứng dụng",
        "Computer Science": "Khoa học máy tính", "Astrophysics": "Vật lý thiên văn"
    ]

    static func clean(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .precomposedStringWithCanonicalMapping
    }

    static func key(_ text: String) -> String {
        let value = clean(text).lowercased()
        // The built-in labels can be shown in either language. Do not duplicate a seed category.
        if let pair = translations.first(where: { $0.value.lowercased() == value }) {
            return pair.key.lowercased()
        }
        return value
    }
}
