import Foundation

nonisolated enum LibraryError: LocalizedError, Equatable {
    case notSignedIn, profileMissing, inactiveAccount, selfConfirm
    case unauthorized(action: String, role: String)
    case emptyField(String), invalidValue(String), invalidState(String)
    case notFound(String), alreadyExists(String), immutable(String), conflict(String)
    case overpayment(maxDue: Int64)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Please sign in first."
        case .profileMissing: return "This account has not been provisioned by the library yet."
        case .inactiveAccount: return "This account is disabled."
        case .selfConfirm: return "A payment must be confirmed by a different staff member than its creator."
        case .unauthorized(let a, let r): return "\(r) is not authorized to: \(a)."
        case .emptyField(let f): return "\(f) cannot be empty."
        case .invalidValue(let f): return "\(f) is invalid."
        case .invalidState(let m): return "\(m)."
        case .notFound(let x): return "\(x) was not found."
        case .alreadyExists(let x): return "\(x) already exists."
        case .immutable(let f): return "\(f) cannot be changed once issued."
        case .conflict(let m): return "Conflict: \(m). Refresh and try again."
        case .overpayment(let d): return "Amount exceeds the outstanding balance (\(d.vnd))."
        }
    }
}

/// Ngày thư viện = số ngày từ epoch theo giờ Việt Nam (UTC+7).
nonisolated enum LibraryDate {
    static func day(of date: Date) -> Int64 {
        Int64(((date.timeIntervalSince1970 + 7 * 3600) / 86_400).rounded(.down))
    }
}

nonisolated enum FineCalculator {
    static func lateDays(dueDay: Int64, on today: Int64) -> Int64 { max(0, today - dueDay) }
    /// Bậc 1 cho `tierDays` ngày đầu, bậc 2 cho các ngày sau (lấy từ snapshot trên phiếu mượn).
    static func overdueFee(dueDay: Int64, on today: Int64, policy: LibrarySettings) -> Int64 {
        let n = lateDays(dueDay: dueDay, on: today)
        return min(n, policy.tierDays) * policy.rateFirst + max(0, n - policy.tierDays) * policy.rateNext
    }
}

nonisolated enum Validators {
    static func newID() -> String { UUID().uuidString.lowercased() }

    static func id(_ value: String, max: Int = 128, field: String = "ID") throws {
        let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        guard (1...max).contains(value.count), value.unicodeScalars.allSatisfy(ok.contains) else {
            throw LibraryError.invalidValue(field)
        }
    }
    static func text(_ value: String, _ field: String, max: Int = 500) throws -> String {
        let t = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw LibraryError.emptyField(field) }
        guard t.unicodeScalars.count <= max else { throw LibraryError.invalidValue(field) }
        return t
    }
    static func optional(_ value: String?) -> String? {
        let t = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? nil : t
    }
    static func isbn(_ value: String?) throws -> String? {
        guard let raw = optional(value) else { return nil }
        let s = raw.uppercased().filter { $0 != "-" && $0 != " " }
        guard s.range(of: "^([0-9]{13}|[0-9]{9}[0-9X])$", options: .regularExpression) != nil else {
            throw LibraryError.invalidValue("ISBN")
        }
        return s
    }
}

nonisolated extension Int64 {
    var vnd: String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return (f.string(from: NSNumber(value: self)) ?? "0") + " ₫"
    }
}
