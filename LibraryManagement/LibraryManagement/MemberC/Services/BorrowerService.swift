import Foundation

/// Hồ sơ người mượn (Staff). Email và liên kết UID do provisioning quản lý.
nonisolated final class BorrowerService {
    private let core: LibraryCore
    init(core: LibraryCore) { self.core = core }

    func search(_ keyword: String = "") async throws -> [Borrower] {
        try core.require(.handleCirculation, "Search borrowers")
        let k = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        return try await core.store.query("borrowers", where: [:])
            .map { Borrower(id: $0.id, fields: $0.data) }
            .filter { k.isEmpty || $0.name.lowercased().contains(k) || ($0.phone ?? "").contains(k) || $0.id.lowercased().contains(k) }
    }
    func profile(_ id: String) async throws -> Borrower {
        try core.requireAccess(toBorrower: id)
        guard let f = try await core.store.get("borrowers", id) else { throw LibraryError.notFound("Borrower") }
        return Borrower(id: id, fields: f)
    }

    func register(id: String = Validators.newID(), name: String, phone: String?, op: String) async throws {
        try core.require(.handleCirculation, "Register a borrower")
        try Validators.id(op, max: 62)
        var f = try Self.fields(name: name, phone: phone, active: true, op: op)
        // The creation rule accepts exactly four fields. Phone is set through a separate update.
        let contact = f.str("phone")
        f.removeValue(forKey: "phone")
        f["uid"] = .null
        try await core.execute([Receipt(op: op, action: .borrower, target: id)]) { tx in
            guard try tx.get("borrowers", id) == nil else { throw LibraryError.alreadyExists("Card ID") }
            try tx.create("borrowers", id, f)
            return [:]
        }
        if let contact {
            try await core.execute([Receipt(op: op + "-p", action: .borrower, target: id)]) { tx in
                guard let card = try tx.get("borrowers", id), card.str("lastOp") == op else {
                    throw LibraryError.conflict("Card has changed")
                }
                try tx.update("borrowers", id, ["phone": .string(contact), "lastOp": .string(op + "-p")])
                return [:]
            }
        }
    }
    func update(id: String, name: String, phone: String?, active: Bool, op: String) async throws {
        try core.require(.handleCirculation, "Update a borrower")
        let f = try Self.fields(name: name, phone: phone, active: active, op: op)
        try await core.execute([Receipt(op: op, action: .borrower, target: id)]) { tx in
            try tx.update("borrowers", id, f)
            return [:]
        }
    }
    private static func fields(name: String, phone: String?, active: Bool, op: String) throws -> Fields {
        let p = Validators.optional(phone)
        if let p, p.range(of: "^[0-9+ ]{8,15}$", options: .regularExpression) == nil {
            throw LibraryError.invalidValue("Phone number")
        }
        return ["displayName": .string(try Validators.text(name, "Name", max: 255)),
                "phone": .opt(p), "active": .bool(active), "lastOp": .string(op)]
    }
}
