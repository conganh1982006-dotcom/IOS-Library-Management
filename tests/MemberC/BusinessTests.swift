import Foundation

var passed = 0, failed = 0
nonisolated func check(_ name: String, _ ok: Bool) {
    if ok { passed += 1; print("PASS  \(name)") } else { failed += 1; print("FAIL  \(name)") }
}
nonisolated func rejects(_ name: String, _ work: () async throws -> Void) async {
    do { try await work(); check(name, false) } catch { check("\(name) → \(error.localizedDescription)", true) }
}
nonisolated func id() -> String { Validators.newID() }

@main
nonisolated struct BusinessTests {
    static func main() async throws {
        let store = InMemoryStore(), accounts = MemoryAuth()
        MCSampleData.load(into: store, auth: accounts)
        let core = LibraryCore(store: store)
        let auth = AuthService(core: core, provider: accounts)
        let catalog = CatalogService(core: core), borrowers = BorrowerService(core: core)
        let damage = DamageService(core: core), closing = LoanClosingService(core: core)
        let fines = FineService(core: core), pay = PaymentService(core: core), dash = DashboardService(core: core)
        func login(_ name: String) async throws { _ = try await auth.signIn(email: "\(name)@library.example", password: "demo123") }
        func copy(_ cid: String) async throws -> MCBookCopy { try await core.load(MCBookCopy.self, cid) }

        // Công thức phạt
        let p = MCSampleData.policy
        for (late, fee) in [(0, 0), (6, 6_000), (10, 10_000), (11, 12_000)] as [(Int64, Int64)] {
            check("fine \(late) days = \(fee)", FineCalculator.overdueFee(dueDay: 100, on: 100 + late, policy: p) == fee)
        }

        // Auth + phân quyền + OOP
        await rejects("wrong password") { _ = try await auth.signIn(email: "staff@library.example", password: "nope") }
        await rejects("signed out cannot read") { _ = try await catalog.books() }
        try await login("borrower")
        check("reader class", core.user is Reader && core.user?.canEditCatalog() == false)
        var debt = try await fines.summary(borrowerId: "demo-borrower")
        check("before return: outstanding 0, estimate 6000", debt == DebtSummary(outstandingVnd: 0, estimatedOverdueVnd: 6_000))
        await rejects("reader cannot create authors") {
            try await catalog.saveAuthor(AuthorDraft(name: "An"), op: id(), createOnly: true)
        }
        await rejects("reader cannot add categories") {
            try await catalog.createCategory(id: id(), name: "Reading", op: id())
        }
        await rejects("reader cannot retire") { try await catalog.retireCopy(id: "C003", reason: "x", op: id()) }
        await rejects("reader cannot close loan") { try await closing.close(itemId: "T001_0", mode: .normal, op: id()) }
        await rejects("reader cannot see others") { _ = try await fines.summary(borrowerId: "someone-else") }

        // Trả trễ + idempotency
        try await login("staff")
        check("librarian class", core.user is Librarian && core.user?.canManageTransactions() == true)
        await rejects("librarian cannot edit catalog") { try await catalog.createCategory(id: "new", name: "X", op: id()) }
        let ret = id()
        try await closing.close(itemId: "T001_0", mode: .normal, op: ret)
        try await closing.close(itemId: "T001_0", mode: .normal, op: ret)
        check("replay keeps one fine", try await fines.fines().count == 1)
        await rejects("reused command ID") { try await closing.close(itemId: "T001_1", mode: .normal, op: ret) }
        await rejects("close twice") { try await closing.close(itemId: "T001_0", mode: .normal, op: id()) }
        check("copy available again", try await copy("C001").status == .available)
        debt = try await fines.summary(borrowerId: "demo-borrower")
        check("after return: outstanding 6000, estimate 0", debt == DebtSummary(outstandingVnd: 6_000, estimatedOverdueVnd: 0))

        // Thanh toán
        try await login("borrower")
        await rejects("overpayment") { try await pay.initiate(fineId: "T001_0_late", amount: 7_000, op: id()) }
        let payId = id()
        try await pay.initiate(fineId: "T001_0_late", amount: 2_000, op: payId)
        try await pay.initiate(fineId: "T001_0_late", amount: 2_000, op: payId)
        await rejects("same payment ID, other amount") { try await pay.initiate(fineId: "T001_0_late", amount: 3_000, op: payId) }
        await rejects("reader cannot confirm") { try await pay.confirm(paymentId: payId, op: id()) }
        check("pending does not reduce debt", try await fines.summary(borrowerId: "demo-borrower").outstandingVnd == 6_000)
        try await login("staff")
        try await pay.confirm(paymentId: payId, op: id())
        await rejects("confirm twice") { try await pay.confirm(paymentId: payId, op: id()) }
        let own = id()
        try await pay.initiate(fineId: "T001_0_late", amount: 1_000, op: own)
        await rejects("self confirm") { try await pay.confirm(paymentId: own, op: id()) }
        try await login("admin")
        try await pay.confirm(paymentId: own, op: id())
        try await login("staff")
        try await fines.waive(fineId: "T001_0_late", amount: 500, reason: "Goodwill", op: id())
        await rejects("waive above balance") { try await fines.waive(fineId: "T001_0_late", amount: 9_000, reason: "x", op: id()) }
        check("debt = 6000 - 3000 - 500", try await core.load(MCFine.self, "T001_0_late").outstandingVnd == 2_500)

        // Hư hỏng & sửa chữa
        let r1 = DamageEntry(copyId: "C003", reason: "Broken spine"), r2 = DamageEntry(copyId: "C004", reason: "Water damage")
        try await damage.report([r1, r2])
        let r3 = DamageEntry(copyId: "C003", reason: "Missing page")
        try await damage.report([r3])
        var s = try await dash.stats()
        check("2 copies damaged although 3 issues", s.damaged == 2)
        await rejects("duplicate copy in batch") {
            try await damage.report([DamageEntry(copyId: "C005", reason: "a"), DamageEntry(copyId: "C005", reason: "b")])
        }
        await rejects("borrowed copy cannot be reported") { try await damage.report([DamageEntry(copyId: "C002", reason: "a")]) }
        try await damage.startRepair(reportId: r1.op, op: id())
        check("under repair", try await copy("C003").status == .underRepair)
        try await damage.resolve(reportId: r1.op, resolution: "Rebound", repairCost: 20_000, op: id())
        check("still damaged (1 issue left)", try await copy("C003").status == .damaged)
        try await damage.resolve(reportId: r3.op, resolution: "Page replaced", op: id())
        check("available when all resolved", try await copy("C003").status == .available)
        await rejects("resolve twice") { try await damage.resolve(reportId: r3.op, resolution: "again", op: id()) }
        check("repair cost creates no debt", try await fines.fines().count == 1)

        // Trả hỏng, đền bù, mất sách
        let dmg = id()
        try await closing.close(itemId: "T001_1", mode: .damaged(reason: "Torn cover", type: "COVER", severity: nil), op: dmg)
        check("damaged return", try await copy("C002").status == .damaged)
        try await fines.assess(itemId: "T001_1", reportId: dmg, charge: CompensationCharge(assessedVnd: 50_000), reason: "Cover", op: id())
        await rejects("assess same cause twice") {
            try await fines.assess(itemId: "T001_1", reportId: dmg, charge: CompensationCharge(assessedVnd: 1), reason: "x", op: id())
        }
        await rejects("lost fee needs LOST item") {
            try await fines.assess(itemId: "T001_1", charge: CompensationCharge(assessedVnd: 1), reason: "x", op: id())
        }
        store.seed("copies", "C006", ["bookId": .string("B001"), "status": .string("BORROWED"), "activeLoanItemId": .string("T001_9"),
                                      "openIssues": .int(0), "repairingIssues": .int(0)])
        var lostFields = try await store.get("loanItems", "T001_1")!
        lostFields["copyId"] = .string("C006"); lostFields["state"] = .string("ACTIVE"); lostFields["dueDay"] = .int(core.today - 11)
        store.seed("loanItems", "T001_9", lostFields)
        try await closing.close(itemId: "T001_9", mode: .lost, op: id())
        try await fines.assess(itemId: "T001_9", charge: CompensationCharge(assessedVnd: 200_000), reason: "Lost", op: id())
        check("lost copy", try await copy("C006").status == .lost)
        check("late fine on lost = 12000", try await core.load(MCFine.self, "T001_9_late").originalVnd == 12_000)

        // Danh mục, người mượn, chính sách
        try await login("admin")
        // Admin creates the category independently. A book carries its ID, never the label.
        let categoryOp = id()
        try await catalog.createCategory(id: "cat-new", name: "  Remote    Sensing ", op: categoryOp)
        try await catalog.createCategory(id: "cat-new", name: "Remote Sensing", op: categoryOp)
        check("category exists before any book uses it", try await catalog.categories().count == 2)
        check("category clean and replay", try await core.load(MCCategory.self, "cat-new").name == "Remote Sensing")
        await rejects("blank category") { try await catalog.createCategory(id: id(), name: "    ", op: id()) }
        await rejects("category duplicate after normalization") {
            try await catalog.createCategory(id: "different", name: "remote   SENSING", op: id())
        }
        await rejects("same category ID cannot overwrite") {
            try await catalog.createCategory(id: "cat-new", name: "Geology", op: id())
        }
        await rejects("duplicate of legacy ID") {
            try await catalog.createCategory(id: "cat-other", name: "software engineering", op: id())
        }
        check("Vietnamese alias of built-in category", CategoryName.key(" Vật  Lý ") == CategoryName.key("Physics"))
        check("accents preserved", CategoryName.key("Văn") != CategoryName.key("Vận"))
        store.seed("categories", "archived", ["name": .string("Old"), "active": .bool(false)])
        let beforeBooks = try await catalog.books().count
        for key in ["", "missing", "archived"] {
            await rejects("cannot save with invalid category " + key) {
                let bad = MCBookEdit(id: "blocked", title: "Invalid", authorIDs: ["au-martin"], categoryID: key,
                                     synopsis: nil, isNew: true, copies: 1)
                try await bad.save(core: core, op: "bad-op")
            }
        }
        check("no orphan author on invalid category", try await store.get("authors", "au-bad-op") == nil)
        check("no book on invalid category", try await catalog.books().count == beforeBooks)
        await rejects("low level create needs a category") {
            try await catalog.saveBook(BookDraft(title: "Unclassified"), op: id())
        }
        var draft = BookDraft(); draft.title = "Refactoring"; draft.isbn = "978-0134757599"
        draft.categoryId = "cat-se"; draft.authorIds = ["au-martin"]
        try await catalog.saveBook(draft, op: id())
        check("book found by search", try await catalog.books(keyword: "refact").count == 1)
        check("search by author", try await catalog.books(keyword: "martin").count == 3)
        var dup = BookDraft(); dup.categoryId = "cat-se"; dup.title = "Copycat"; dup.isbn = "9780134757599"
        await rejects("duplicate ISBN") { try await catalog.saveBook(dup, op: id()) }
        draft.isbn = "9780000000000"
        await rejects("ISBN is immutable") { try await catalog.saveBook(draft, op: id()) }
        draft.isbn = "9780134757599"; draft.active = false
        try await catalog.saveBook(draft, op: id())
        check("archived book hidden", try await catalog.books(keyword: "refact").isEmpty)
        var author = AuthorDraft(); author.name = "Martin Fowler"
        try await catalog.saveAuthor(author, op: id())
        let now = CatalogService.currentYear
        for year in [0, now + 1] {
            await rejects("reject invalid birth year") {
                try await catalog.saveAuthor(AuthorDraft(name: "An", birthYear: year), op: id(), createOnly: true)
            }
        }
        for key in ["one", "two", "three", "four", "five"] {
            let d = AuthorDraft(id: key, name: "An", birthYear: key == "one" ? 1976 : nil, biography: "Kept")
            try await catalog.saveAuthor(d, op: id(), createOnly: true)
        }
        await rejects("no overwrite on create") {
            try await catalog.saveAuthor(AuthorDraft(id: "one", name: "Other"), op: id(), createOnly: true)
        }
        try await catalog.setBirthYear(id: "two", previous: nil, year: 1982, op: id())
        check("update year preserves biography", try await store.get("authors", "two")?.str("biography") == "Kept")
        await rejects("stale birth year") {
            try await catalog.setBirthYear(id: "two", previous: nil, year: 1976, op: id())
        }
        store.seed("authors", "past", ["name": .string("Past"), "active": .bool(false)])
        func editAuthors(_ ids: [String], original: [String] = []) -> MCBookEdit {
            MCBookEdit(id: "collection", title: "Collected", authorIDs: ids, originalAuthorIDs: original,
                       categoryID: "cat-se", synopsis: nil, isNew: original.isEmpty, copies: 0)
        }
        for ids in [[], ["one", "one"], ["past"], ["missing"], ["one", "two", "past"]] {
            await rejects("invalid credits: " + ids.joined(separator: ",")) {
                try await editAuthors(ids).save(core: core, op: id())
            }
        }
        check("invalid credits leave no book", try await store.get("books", "collection") == nil)
        let all = ["one", "three", "two", "four", "five"]
        try await editAuthors(all).save(core: core, op: "multi")
        try await editAuthors(all).save(core: core, op: "multi")
        check("five authors keep order on retry", try await store.get("books", "collection")?.strings("authorIds") == all)
        try await editAuthors(["two", "one"], original: all).save(core: core, op: "reorder")
        await rejects("cannot overwrite more recent book credits") {
            try await editAuthors(["one"], original: all).save(core: core, op: "outdated")
        }
        check("same names stored by ID", try await store.get("books", "collection")?.strings("authorIds") == ["two", "one"])
        try await catalog.addCopy(id: "C100", bookId: "B001", condition: .new, barcode: "000123", op: id())
        await rejects("duplicate barcode") { try await catalog.addCopy(bookId: "B001", barcode: "000123", op: id()) }
        try await catalog.updateCopy(id: "C100", condition: .good, shelf: "A-01", barcode: "000123", op: id())
        try await catalog.retireCopy(id: "C100", reason: "Old edition", op: id())
        check("retired", try await copy("C100").status == .retired)
        try await borrowers.register(id: "br-2", name: "Trần Đông", phone: "0903333333", op: id())
        try await borrowers.update(id: "br-2", name: "Trần Đông", phone: "0903333333", active: false, op: id())
        check("borrower search", try await borrowers.search("đông").first?.isActive == false)
        try await dash.updatePolicy(LibrarySettings(loanDays: 21, renewalDays: 7, tierDays: 5, rateFirst: 2_000, rateNext: 4_000), op: id())
        check("old ticket keeps snapshot", try await core.load(MCLoanTicket.self, "T001").policy == p)
        await rejects("invalid policy") {
            try await dash.updatePolicy(LibrarySettings(loanDays: 0, renewalDays: 7, tierDays: 5, rateFirst: 1, rateNext: 1), op: id())
        }
        s = try await dash.stats()
        check("dashboard money", s.collectedVnd == 3_000 && s.outstandingVnd == 2_500 + 50_000 + 12_000 + 200_000)
        try await auth.updatePreferences(language: "vi", darkMode: true)
        check("preferences saved", try await store.get("users", "u-admin")?.map("preferences")?.bool("darkMode") == true)

        // Invariant của MCBook (proposal)
        let book = try await catalog.books(keyword: "B002").first!
        await rejects("checkout above stock") { try book.checkout(quantity: book.availableQuantity + 1) }

        print("\n\(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
