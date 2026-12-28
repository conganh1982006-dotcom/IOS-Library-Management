import Foundation

/// Một thao tác có cùng ID qua mọi lần thử lại. Các dịch vụ nhận UID từ phiên Auth.
nonisolated enum MemberCCommand {
    case payment(fine: String, amount: Int64)
    case confirm(String)
    case waive(fine: String, amount: Int64, reason: String)
    case assess(item: String, report: String?, amount: Int64, reason: String)
    case damage([DamageEntry])
    case repair(String)
    case resolve(report: String, resolution: String, cost: Int64?)
    case retire(copy: String, reason: String)
    case copyInfo(copy: String, condition: CopyCondition?, shelf: String?, barcode: String?)
    case policy(LibrarySettings)
    case card(id: String?, name: String, phone: String?, active: Bool)
    case createAuthor(id: String, name: String, birthYear: Int64?)
    case updateBirthYear(id: String, previous: Int64?, year: Int64?)
    case createCategory(id: String, name: String)
    case catalog(MCBookEdit)
    case visibility(book: String, hidden: Bool)
    case preferences(language: String, dark: Bool)

    func execute(store: DocumentStore, uid: String, op: String) async throws {
        guard let fields = try await store.get("users", uid) else { throw LibraryError.profileMissing }
        let core = LibraryCore(store: store)
        core.user = try LibraryUser.make(id: uid, fields: fields)
        _ = try core.signedIn()
        switch self {
        case let .payment(fine, amount):
            try await PaymentService(core: core).initiate(fineId: fine, amount: amount, op: op)
        case .confirm(let id):
            try await PaymentService(core: core).confirm(paymentId: id, op: op)
        case let .waive(fine, amount, reason):
            try await FineService(core: core).waive(fineId: fine, amount: amount, reason: reason, op: op)
        case let .assess(item, report, amount, reason):
            try await FineService(core: core).assess(itemId: item, reportId: report,
                charge: CompensationCharge(assessedVnd: amount), reason: reason, op: op)
        case .damage(let entries):
            try await DamageService(core: core).report(entries, batchId: op)
        case .repair(let report):
            try await DamageService(core: core).startRepair(reportId: report, op: op)
        case let .resolve(report, resolution, cost):
            try await DamageService(core: core).resolve(reportId: report, resolution: resolution, repairCost: cost, op: op)
        case let .retire(copy, reason):
            try await CatalogService(core: core).retireCopy(id: copy, reason: reason, op: op)
        case let .copyInfo(copy, condition, shelf, barcode):
            try await CatalogService(core: core).updateCopy(id: copy, condition: condition, shelf: shelf, barcode: barcode, op: op)
        case .policy(let settings):
            try await DashboardService(core: core).updatePolicy(settings, op: op)
        case let .card(id, name, phone, active):
            let service = BorrowerService(core: core)
            if let id {
                try await service.update(id: id, name: name, phone: phone, active: active, op: op)
            } else {
                try await service.register(id: "card-" + op, name: name, phone: phone, op: op)
            }
        case let .createAuthor(id, name, year):
            let draft = AuthorDraft(id: id, name: CategoryName.clean(name), birthYear: year)
            try await CatalogService(core: core).saveAuthor(draft, op: op, createOnly: true)
        case let .updateBirthYear(id, previous, year):
            try await CatalogService(core: core).setBirthYear(id: id, previous: previous, year: year, op: op)
        case let .createCategory(id, name):
            try await CatalogService(core: core).createCategory(id: id, name: name, op: op)
        case .catalog(let edit):
            try await edit.save(core: core, op: op)
        case let .visibility(id, hidden):
            try core.require(.manageCatalog, "Change visibility")
            try await core.execute([Receipt(op: op, action: .book, target: id)]) { tx in
                _ = try tx.require(MCBook.self, id)
                try tx.update("books", id, ["active": .bool(!hidden), "lastOp": .string(op)])
                return [:]
            }
        case let .preferences(language, dark):
            guard ["en", "vi"].contains(language) else { throw LibraryError.invalidValue("Language") }
            try await store.transaction { tx in
                try tx.update("users", uid, ["preferences": .map(["language": .string(language), "darkMode": .bool(dark)])])
            }
        }
    }
}

/// Giữ nguyên các field ấn bản mà form của A không sửa. Các ID cho việc tạo mới đều cố định theo op.
nonisolated struct MCBookEdit {
    let id, title: String
    let authorIDs: [String]
    // Snapshot from when the form was opened. Do not overwrite a concurrent change of credits.
    var originalAuthorIDs: [String] = []
    let categoryID: String
    let synopsis: String?
    let isNew: Bool
    let copies: Int

    func save(core: LibraryCore, op: String) async throws {
        try core.require(.manageCatalog, "Edit books")
        try Validators.id(id)
        let title = try Validators.text(title, "Title", max: 255)
        if let synopsis { _ = try Validators.text(synopsis, "Summary", max: 8000) }
        guard (0...99).contains(copies) else { throw LibraryError.invalidValue("Copies") }
        try Validators.id(categoryID, field: "Category ID")
        guard !authorIDs.isEmpty, Set(authorIDs).count == authorIDs.count,
              !isNew || originalAuthorIDs.isEmpty else { throw LibraryError.invalidValue("Authors") }
        for authorID in authorIDs { try Validators.id(authorID, field: "Author ID") }
        let service = CatalogService(core: core)
        let existing = try await core.store.get("books", id)
        if !isNew && existing == nil { throw LibraryError.notFound("Book") }
        if !isNew && copies > 0 && existing?.bool("active") == false {
            throw LibraryError.invalidState("Unhide the book first")
        }

        // Firestore authorsValid limits additions to two per write, not two per book.
        // Derive each step from the original draft so retry can replay the same receipts.
        let additions = authorIDs.filter { !originalAuthorIDs.contains($0) }
        let count = max(1, (additions.count + 1) / 2)
        if count > 1 {
            let available = Set(try await service.authors().filter { $0.isActive }.map(\.id))
            guard Set(authorIDs).isSubset(of: available) else { throw LibraryError.invalidValue("Authors") }
        }
        for step in 0..<count {
            let final = step == count - 1
            let receipt = final ? op : op + "-authors-" + String(step)
            let prior = originalAuthorIDs + Array(additions.prefix(step * 2))
            // Keep current credits until the final edit. New books stay hidden until complete.
            let ids = final ? authorIDs : originalAuthorIDs + Array(additions.prefix((step + 1) * 2))
            if isNew && step == 0 {
                let draft = BookDraft(id: id, title: title, categoryId: categoryID, authorIds: ids,
                                      synopsis: synopsis, active: final)
                try await service.saveBook(draft, op: receipt, createOnly: true)
                continue
            }
            try await core.execute([Receipt(op: receipt, action: .book, target: id)]) { tx in
                let current = try tx.require(MCBook.self, id)
                guard current.authorIds == prior else { throw LibraryError.conflict("Reload book authors") }
                if step > 0 {
                    let previous = op + "-authors-" + String(step - 1)
                    guard try tx.get("books", id)?.str("lastOp") == previous else {
                        throw LibraryError.conflict("Reload book")
                    }
                }
                try CatalogService.requireActiveCategory(categoryID, in: tx)
                try CatalogService.requireActiveAuthors(authorIDs, in: tx)
                var update: Fields = ["authorIds": .strings(ids), "lastOp": .string(receipt)]
                if final {
                    update["title"] = .string(title)
                    update["titleKey"] = .string(title.lowercased())
                    update["categoryId"] = .string(categoryID)
                    if isNew { update["active"] = .bool(true) }
                    if let synopsis { update["synopsis"] = .string(synopsis) }
                }
                try tx.update("books", id, update)
                return [:]
            }
        }
        // Một commit cho mỗi cuốn để giữ giới hạn đọc của Rules. Retry bỏ qua receipt đã có.
        for index in 0..<copies {
            let key = op + "-" + String(index + 1)
            let code = String(id.prefix(96)) + "-" + String(op.prefix(8)) + "-" + String(index + 1)
            try await service.addCopy(id: code, bookId: id, op: key)
        }
    }
}
