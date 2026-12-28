import Foundation

/// Dữ liệu mẫu cho kho trong bộ nhớ (chạy được ngay, không cần Firebase). Mật khẩu demo: demo123
nonisolated enum MCSampleData {
    static let password = "demo123"
    static let policy = LibrarySettings(loanDays: 14, renewalDays: 7, tierDays: 10, rateFirst: 1_000, rateNext: 2_000)

    static func load(into store: InMemoryStore, auth: MemoryAuth, now: Date = Date()) {
        let today = LibraryDate.day(of: now)
        for (uid, email, role, borrower) in [
            ("u-reader", "borrower@library.example", "BORROWER", "demo-borrower" as String?),
            ("u-staff", "staff@library.example", "STAFF", nil),
            ("u-admin", "admin@library.example", "ADMIN", nil)] {
            auth.add(email: email, password: password, uid: uid)
            store.seed("users", uid, ["role": .string(role), "active": .bool(true),
                                      "displayName": .string(role.capitalized + " Demo"), "borrowerId": .opt(borrower)])
        }
        store.seed("borrowers", "demo-borrower", ["uid": .string("u-reader"), "displayName": .string("Borrower Demo"),
                                                  "phone": .string("0901111111"), "active": .bool(true)])
        store.seed("settings", "default", policy.fields)
        store.seed("categories", "cat-se", ["name": .string("Software Engineering"), "active": .bool(true)])
        store.seed("authors", "au-martin", ["name": .string("Robert C. Martin"), "active": .bool(true)])
        for (id, title) in [("B001", "Clean Code"), ("B002", "Clean Architecture")] {
            store.seed("books", id, ["title": .string(title), "titleKey": .string(title.lowercased()),
                                     "categoryId": .string("cat-se"), "authorIds": .strings(["au-martin"]),
                                     "isbn": .null, "active": .bool(true), "availableCount": .int(0)])
        }
        func copy(_ id: String, _ book: String, _ status: MCCopyStatus, loan: String? = nil) {
            store.seed("copies", id, ["bookId": .string(book), "status": .string(status.rawValue),
                                      "barcode": .null, "activeLoanItemId": .opt(loan),
                                      "openIssues": .int(0), "repairingIssues": .int(0)])
        }
        copy("C001", "B001", .borrowed, loan: "T001_0")
        copy("C002", "B002", .borrowed, loan: "T001_1")
        copy("C003", "B001", .available)
        copy("C004", "B001", .available)
        copy("C005", "B002", .available)
        store.seed("loanTickets", "T001", ["borrowerId": .string("demo-borrower"), "policy": .map(policy.fields),
                                           "copyIds": .strings(["C001", "C002"]), "bookIds": .strings(["B001", "B002"])])
        // T001_0 đã trễ 6 ngày, T001_1 còn hạn 5 ngày
        for (slot, copyId, book, due) in [(0, "C001", "B001", today - 6), (1, "C002", "B002", today + 5)] {
            store.seed("loanItems", "T001_\(slot)", [
                "ticketId": .string("T001"), "copyId": .string(copyId), "bookId": .string(book),
                "borrowerId": .string("demo-borrower"), "slot": .int(Int64(slot)), "state": .string("ACTIVE"),
                "originalDueDay": .int(due), "dueDay": .int(due), "renewals": .int(0)])
        }
    }
}
