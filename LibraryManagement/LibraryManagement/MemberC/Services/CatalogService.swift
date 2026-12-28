import Foundation

nonisolated struct BookDraft {
    var id = Validators.newID()
    var title = ""
    var categoryId: String? = nil
    var authorIds: [String] = []
    var isbn: String? = nil
    var synopsis: String? = nil
    var coverUrl: String? = nil
    var publisher: String? = nil
    var languageCode: String? = nil
    var edition: String? = nil
    var publicationYear: Int64? = nil
    var pageCount: Int64? = nil
    var active = true
}
nonisolated struct AuthorDraft {
    var id = Validators.newID()
    var name = ""
    var birthYear: Int64? = nil
    var biography: String? = nil
    var nationality: String? = nil
    var portraitUrl: String? = nil
    var active = true
}

/// Sách, tác giả, thể loại, bản sao. Không xoá cứng: "Delete" = active false / RETIRED.
nonisolated final class CatalogService {
    private let core: LibraryCore
    init(core: LibraryCore) { self.core = core }

    // MARK: Đọc
    func books(keyword: String = "", categoryId: String? = nil, includeArchived: Bool = false) async throws -> [MCBook] {
        let user = try core.signedIn()
        let books = try await core.list(MCBook.self, where: includeArchived ? [:] : ["active": .bool(true)])
        // Borrower chỉ được query copy AVAILABLE nên total = available.
        let copies = try await core.list(MCBookCopy.self, where: user.canManageTransactions()
                                         ? [:] : ["status": .string(MCCopyStatus.available.rawValue)])
        let stock = Dictionary(grouping: copies.filter { $0.status != .retired && $0.status != .lost }, by: \.bookId)
        let k = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        // FR2: tìm theo tên sách, tác giả, ISBN hoặc mã sách (lọc thể loại qua categoryId).
        var authorHits: Set<String> = []
        if !k.isEmpty {
            let all = try await core.list(MCAuthor.self)
            authorHits = Set(all.filter { $0.name.lowercased().contains(k) }.map(\.id))
        }
        return books.filter { b in
            (categoryId == nil || b.categoryId == categoryId)
                && (k.isEmpty || b.title.lowercased().contains(k) || (b.isbn ?? "").lowercased().contains(k)
                    || b.id.lowercased().contains(k) || !authorHits.isDisjoint(with: b.authorIds))
        }
        .map { b in
            let list = stock[b.id] ?? []
            b.setStock(total: list.count, available: list.filter { $0.status == .available }.count)
            return b
        }
        .sorted { $0.title < $1.title }
    }
    func authors() async throws -> [MCAuthor] { try await core.list(MCAuthor.self) }
    func categories() async throws -> [MCCategory] { try await core.list(MCCategory.self) }
    func copies(bookId: String) async throws -> [MCBookCopy] {
        var filter: Fields = ["bookId": .string(bookId)]
        if try !core.signedIn().canManageTransactions() { filter["status"] = .string(MCCopyStatus.available.rawValue) }
        return try await core.list(MCBookCopy.self, where: filter)
    }

    // MARK: Sách (tạo / sửa / lưu trữ)
    func saveBook(_ d: BookDraft, op: String, createOnly: Bool = false) async throws {
        try core.require(.manageCatalog, "Manage books")
        let title = try Validators.text(d.title, "Title", max: 255)
        guard let categoryID = d.categoryId else { throw LibraryError.emptyField("Category") }
        try Validators.id(categoryID, field: "Category ID")
        let isbn = try Validators.isbn(d.isbn)
        if let y = d.publicationYear, !(1...9999).contains(y) { throw LibraryError.invalidValue("Publication year") }
        if let p = d.pageCount, p <= 0 { throw LibraryError.invalidValue("Page count") }
        guard !d.authorIds.isEmpty else { throw LibraryError.emptyField("Author") }
        guard Set(d.authorIds).count == d.authorIds.count else { throw LibraryError.invalidValue("Duplicate author") }

        try await core.execute([Receipt(op: op, action: .book, target: d.id)]) { tx in
            let old = try tx.get("books", d.id)
            if createOnly && old != nil { throw LibraryError.alreadyExists("Book ID") }
            try Self.requireActiveCategory(categoryID, in: tx)
            let added = d.authorIds.filter { !(old?.strings("authorIds") ?? []).contains($0) }
            guard added.count <= 2 else { throw LibraryError.invalidValue("At most 2 new authors per save; authors") }
            try Self.requireActiveAuthors(d.authorIds, in: tx)

            var f: Fields = [
                "title": .string(title), "titleKey": .string(title.lowercased()),
                "categoryId": .string(categoryID), "authorIds": .strings(d.authorIds), "isbn": .opt(isbn),
                "synopsis": .opt(Validators.optional(d.synopsis)), "coverUrl": .opt(Validators.optional(d.coverUrl)),
                "publisher": .opt(Validators.optional(d.publisher)), "languageCode": .opt(Validators.optional(d.languageCode)),
                "edition": .opt(Validators.optional(d.edition)), "publicationYear": .opt(d.publicationYear),
                "pageCount": .opt(d.pageCount), "active": .bool(d.active), "lastOp": .string(op)]
            let claim = try Self.claim(tx, "isbnClaims", old: old?.str("isbn"), new: isbn, field: "ISBN")
            if old == nil {
                f["availableCount"] = .int(0)          // số mở sổ, không dùng để tính tồn
                try tx.create("books", d.id, f)
            } else {
                try tx.update("books", d.id, f)
            }
            if let claim { try tx.create("isbnClaims", claim, ["ownerId": .string(d.id)]) }
            return [:]
        }
    }

    /// ISBN / barcode: cấp một lần, không đổi. Trả về mã cần tạo claim (nếu mới).
    private static func claim(_ tx: StoreTransaction, _ collection: String, old: String?, new: String?,
                              field: String) throws -> String? {
        if let old, old != new { throw LibraryError.immutable(field) }
        guard old == nil, let new else { return nil }
        guard try tx.get(collection, new) == nil else { throw LibraryError.alreadyExists("\(field) \(new)") }
        return new
    }

    // MARK: Tác giả & thể loại
    static func requireActiveAuthors(_ ids: [String], in tx: StoreTransaction) throws {
        for id in ids {
            try Validators.id(id, field: "Author ID")
            guard try tx.require(MCAuthor.self, id).isActive else {
                throw LibraryError.invalidState("Select active authors")
            }
        }
    }

    static var currentYear: Int64 {
        Int64(Calendar(identifier: .gregorian).component(.year, from: Date()))
    }

    func setBirthYear(id: String, previous: Int64?, year: Int64?, op: String) async throws {
        try core.require(.manageCatalog, "Manage authors")
        if let year, !(1...Self.currentYear).contains(year) { throw LibraryError.invalidValue("Birth year") }
        try await core.execute([Receipt(op: op, action: .author, target: id)]) { tx in
            let author = try tx.require(MCAuthor.self, id)
            guard author.isActive, author.birthYear == previous else { throw LibraryError.conflict("Reload author") }
            try tx.update("authors", id, ["birthYear": .opt(year), "lastOp": .string(op)])
            return [:]
        }
    }

    func saveAuthor(_ d: AuthorDraft, op: String, createOnly: Bool = false) async throws {
        try core.require(.manageCatalog, "Manage authors")
        let name = try Validators.text(d.name, "Author name", max: 255)
        if let y = d.birthYear, !(1...Self.currentYear).contains(y) { throw LibraryError.invalidValue("Birth year") }
        let f: Fields = ["name": .string(name), "birthYear": .opt(d.birthYear),
                         "biography": .opt(Validators.optional(d.biography)),
                         "nationality": .opt(Validators.optional(d.nationality)),
                         "portraitUrl": .opt(Validators.optional(d.portraitUrl)),
                         "active": .bool(d.active), "lastOp": .string(op)]
        try await core.execute([Receipt(op: op, action: .author, target: d.id)]) { tx in
            if try tx.get("authors", d.id) != nil {
                guard !createOnly else { throw LibraryError.alreadyExists("Author ID") }
                try tx.update("authors", d.id, f)
            } else {
                try tx.create("authors", d.id, f)
            }
            return [:]
        }
    }
    /// Never create a category as a side effect of saving a book.
    func createCategory(id: String, name: String, op: String) async throws {
        try core.require(.manageCatalog, "Manage categories")
        try Validators.id(id, field: "Category ID")
        let clean = try Validators.text(CategoryName.clean(name), "Category name", max: 255)
        let key = CategoryName.key(clean)
        // Legacy IDs (category-1, etc.) do not encode the normalized name.
        let rows = try await categories()
        if rows.contains(where: { $0.id != id && CategoryName.key($0.name) == key }) {
            throw LibraryError.alreadyExists("Category")
        }
        if let existing = rows.first(where: { $0.id == id }), existing.name != clean {
            throw LibraryError.conflict("Category ID already used")
        }
        // The app derives the same ID on all devices. A competing creation cannot overwrite it.
        try await core.execute([Receipt(op: op, action: .category, target: id)]) { tx in
            guard try tx.get("categories", id) == nil else { throw LibraryError.alreadyExists("Category") }
            try tx.create("categories", id, ["name": .string(clean), "active": .bool(true), "lastOp": .string(op)])
            return [:]
        }
    }

    static func requireActiveCategory(_ id: String, in tx: StoreTransaction) throws {
        let category = try tx.require(MCCategory.self, id)
        guard category.isActive, !CategoryName.clean(category.name).isEmpty else {
            throw LibraryError.invalidState("Select an active category")
        }
    }

    // MARK: Bản sao (copy)
    func addCopy(id: String = Validators.newID(), bookId: String, condition: CopyCondition? = nil,
                 shelf: String? = nil, barcode: String? = nil, op: String) async throws {
        try core.require(.manageCatalog, "Add a book copy")
        let code = Validators.optional(barcode)
        if let code { try Validators.id(code, max: 64, field: "Barcode") }
        try await core.execute([Receipt(op: op, action: .copy, target: id)]) { tx in
            guard try tx.require(MCBook.self, bookId).isActive else { throw LibraryError.invalidState("Book is hidden") }
            guard try tx.get("copies", id) == nil else { throw LibraryError.alreadyExists("Copy ID") }
            let claim = try Self.claim(tx, "barcodeClaims", old: nil, new: code, field: "Barcode")
            try tx.create("copies", id, [
                "bookId": .string(bookId), "status": .string(MCCopyStatus.available.rawValue),
                "conditionGrade": .opt(condition?.rawValue), "shelfLocation": .opt(Validators.optional(shelf)),
                "barcode": .opt(code), "activeLoanItemId": .null, "lastOp": .string(op),
                "openIssues": .int(0), "repairingIssues": .int(0)])
            if let claim { try tx.create("barcodeClaims", claim, ["ownerId": .string(id)]) }
            return [:]
        }
    }
    func updateCopy(id: String, condition: CopyCondition?, shelf: String?, barcode: String?, op: String) async throws {
        try core.require(.manageCatalog, "Edit a book copy")
        let code = Validators.optional(barcode)
        if let code { try Validators.id(code, max: 64, field: "Barcode") }
        try await core.execute([Receipt(op: op, action: .copy, target: id)]) { tx in
            let copy = try tx.require(MCBookCopy.self, id)
            let claim = try Self.claim(tx, "barcodeClaims", old: copy.barcode, new: code, field: "Barcode")
            try tx.update("copies", id, ["conditionGrade": .opt(condition?.rawValue),
                                         "shelfLocation": .opt(Validators.optional(shelf)),
                                         "barcode": .opt(code), "lastOp": .string(op)])
            if let claim { try tx.create("barcodeClaims", claim, ["ownerId": .string(id)]) }
            return [:]
        }
    }
    func retireCopy(id: String, reason: String, op: String) async throws {
        try core.require(.manageCatalog, "Retire a book copy")
        let why = try Validators.text(reason, "Reason")
        try await core.execute([Receipt(op: op, action: .retire, target: id, note: why)]) { tx in
            let copy = try tx.require(MCBookCopy.self, id)
            guard copy.status != .borrowed, copy.status != .retired else {
                throw LibraryError.invalidState("A \(copy.status.rawValue) copy cannot be retired")
            }
            try tx.update("copies", id, ["status": .string(MCCopyStatus.retired.rawValue), "lastOp": .string(op)])
            return [:]
        }
    }
}
