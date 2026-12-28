import Foundation

// Record the real Swift commands, including transaction read sets, without any Apple SDK.
// member_c.mjs then executes these sets as authenticated clients against the emulator.
private func json(_ v: DBValue) -> Any {
    switch v {
    case .int(let i): return i
    case .string(let s): return s
    case .bool(let b): return b
    case .array(let a): return a.map(json)
    case .map(let m): return m.mapValues(json)
    case .null: return NSNull()
    case .date(let d): return d.timeIntervalSince1970
    case .serverTime: return "__SERVER_TIME__"
    }
}
private final class Trace: DocumentStore, StoreTransaction {
    var docs: [String: Fields] = [:]
    var uid = ""
    var reads: [String] = []
    var writes: [[String: Any]] = []
    var steps: [[String: Any]] = []
    func get(_ c: String, _ id: String) throws -> Fields? {
        precondition(writes.isEmpty)
        reads.append(c + "/" + id)
        return docs[c + "/" + id]
    }
    func get(_ c: String, _ id: String) async throws -> Fields? { docs[c + "/" + id] }
    func query(_ c: String, where filters: Fields) async throws -> [(id: String, data: Fields)] {
        docs.compactMap { key, row in
            guard key.hasPrefix(c + "/"), filters.allSatisfy({ row[$0.key] == $0.value }) else { return nil }
            return (String(key.dropFirst(c.count + 1)), row)
        }
    }
    func transaction(_ body: @escaping (StoreTransaction) throws -> Void) async throws {
        let old = docs
        reads = []; writes = []
        do { try body(self) } catch { docs = old; throw error }
        if !writes.isEmpty { steps.append(["uid": uid, "reads": reads, "writes": writes]) }
    }
    func create(_ c: String, _ id: String, _ data: Fields) throws {
        let key = c + "/" + id
        precondition(docs[key] == nil)
        docs[key] = data
        writes.append(["path": key, "update": false, "data": data.mapValues(json)])
    }
    func update(_ c: String, _ id: String, _ data: Fields) throws {
        let key = c + "/" + id
        precondition(docs[key] != nil)
        docs[key]?.merge(data) { _, new in new }
        writes.append(["path": key, "update": true, "data": data.mapValues(json)])
    }
    func run(_ actor: String, _ op: String, _ command: MemberCCommand) async throws {
        uid = actor
        try await command.execute(store: self, uid: actor, op: op)
    }
}

@main struct MemberCIntegration {
    static func main() async throws {
        let s = Trace()
        let today = LibraryDay.number()
        let p = LibrarySettings(loanDays: 14, renewalDays: 7, tierDays: 10, rateFirst: 1000, rateNext: 2000)
        s.docs = [
            "categories/legacy": ["active": .bool(true), "name": .string("Space")],
            "users/a": ["active": .bool(true), "role": .string("ADMIN")],
            "users/s": ["active": .bool(true), "role": .string("STAFF")],
            "users/r": ["active": .bool(true), "role": .string("BORROWER"), "borrowerId": .string("b")],
            "users/off": ["active": .bool(false), "role": .string("ADMIN")],
            "settings/default": p.fields.merging(["updatedBy": .null]) { x, _ in x },
            "borrowers/b": ["active": .bool(true), "uid": .string("r"), "displayName": .string("Demo")],
            "loanItems/t_0": ["borrowerId": .string("b"), "ticketId": .string("t"), "dueDay": .int(today - 1),
                              "copyId": .string("loan-copy"), "bookId": .string("new"), "state": .string("ACTIVE")],
            "loanTickets/t": ["borrowerId": .string("b"), "policy": .map(p.fields)],
            "copies/loan-copy": ["bookId": .string("new"), "status": .string("BORROWED"), "activeLoanItemId": .string("t_0"),
                                 "openIssues": .int(0), "repairingIssues": .int(0)]
        ]
        let seed = s.docs.mapValues { $0.mapValues(json) }
        let category = MemberCCommand.createCategory(id: "cat-physics", name: " Physics ")
        try await s.run("a", "create-physics", category)
        try await s.run("a", "create-physics", category)
        precondition(s.steps.count == 1 && s.docs["books/new"] == nil)
        let writers = ["au-one", "au-two", "au-three", "au-four", "au-five", "au-six"]
        for (i, writer) in writers.enumerated() {
            let year: Int64? = i < 2 ? 1960 + Int64(i) : nil
            let c = MemberCCommand.createAuthor(id: writer, name: i < 2 ? "An" : writer, birthYear: year)
            try await s.run("a", writer, c)
            try await s.run("a", writer, c)
        }
        try await s.run("a", "birth", .updateBirthYear(id: "au-three", previous: nil, year: 1985))
        let initial = Array(writers.prefix(3))
        let create = MemberCCommand.catalog(MCBookEdit(id: "new", title: "First title", authorIDs: initial,
            categoryID: "cat-physics", synopsis: "Description", isNew: true, copies: 2))
        try await s.run("a", "save", create)
        precondition(s.docs["books/new"]?.str("categoryId") == "cat-physics")
        precondition(s.docs["books/new"]?.strings("authorIds") == initial)
        let n = s.steps.count
        try await s.run("a", "save", create)
        precondition(s.steps.count == n)
        let revised = ["au-four", "au-two", "au-five", "au-six"]
        let edit = MemberCCommand.catalog(MCBookEdit(id: "new", title: "Second title", authorIDs: revised,
            originalAuthorIDs: initial, categoryID: "legacy", synopsis: nil, isNew: false, copies: 0))
        try await s.run("a", "edit", edit)
        try await s.run("a", "edit", edit)
        precondition(s.docs["books/new"]?.strings("authorIds") == revised)
        precondition(s.docs["books/new"]?.str("categoryId") == "legacy")
        precondition(s.docs.keys.filter { $0.hasPrefix("categories/") }.count == 2)
        try await s.run("a", "hide", .visibility(book: "new", hidden: true))
        try await s.run("a", "show", .visibility(book: "new", hidden: false))
        try await s.run("a", "shelf", .copyInfo(copy: "new-save-1", condition: .good, shelf: "A2", barcode: "code1"))
        try await s.run("s", "reg", .card(id: nil, name: "An", phone: "0900000000", active: true))
        try await s.run("s", "disable", .card(id: "card-reg", name: "An", phone: nil, active: false))
        try await s.run("r", "prefs", .preferences(language: "vi", dark: true))
        try await s.run("a", "policy", .policy(.init(loanDays: 20, renewalDays: 6, tierDays: 5, rateFirst: 500, rateNext: 800)))
        try await s.run("s", "batch", .damage([
            DamageEntry(copyId: "new-save-1", reason: "Binding", op: "i1"),
            DamageEntry(copyId: "new-save-2", reason: "Water", op: "i2")]))
        try await s.run("s", "batch2", .damage([DamageEntry(copyId: "new-save-1", reason: "Pages", op: "i3")]))
        try await s.run("s", "start", .repair("i1"))
        try await s.run("s", "fix1", .resolve(report: "i1", resolution: "Rebound", cost: 1500))
        precondition(s.docs["copies/new-save-1"]?.str("status") == "DAMAGED")
        try await s.run("s", "fix3", .resolve(report: "i3", resolution: "Fixed", cost: nil))
        try await s.run("s", "fix2", .resolve(report: "i2", resolution: "Dried", cost: nil))
        try await s.run("a", "ret", .retire(copy: "new-save-2", reason: "Old edition"))

        // B closes an overdue loan. Its actual payload is the input of the C services below.
        let close = LoanCommand(uid: "s", action: .close(items: ["t_0"], mode: .damaged, reason: "Cover"))
        let plan = LoanPlan(command: close, today: today, timestamp: "__SERVER_TIME__")
        let policy = LoanPolicy(loanDays: 14, renewalDays: 7, tierDays: 10, rateFirst: 1000, rateNext: 2000)
        let ticket = LoanTicket(documentID: "t", issuedDay: today-15, borrowerId: "b", issuedBy: "s",
            requestId: nil, policy: policy, copyIds: ["loan-copy"], bookIds: ["new"])
        let item = LoanItem(documentID: "t_0", ticketId: "t", borrowerId: "b", copyId: "loan-copy", bookId: "new",
            state: "ACTIVE", lastOp: "t", slot: 0, originalDueDay: today-1, dueDay: today-1, renewals: 0,
            closedDay: nil, closedBy: nil, closeMode: nil)
        let copy = BookCopy(documentID: "loan-copy", bookId: "new", status: "BORROWED", activeLoanItemId: "t_0",
            conditionGrade: nil, shelfLocation: nil, barcode: nil, openIssues: 0, repairingIssues: 0)
        let closeWrites = try plan.close([item], tickets: ["t":ticket], copies: [copy])
        s.steps.append(["uid":"s", "reads":[String](), "writes": closeWrites.map { ["path":$0.path, "update":$0.update, "data":$0.data] }])
        for write in closeWrites {
            let fields: Fields = write.data.mapValues { value in
                if let string = value as? String { return .string(string) }
                if let num = value as? NSNumber { return .int(num.int64Value) }
                return .null
            }
            s.docs[write.path, default: [:]].merge(fields) { _, new in new }
        }
        try await s.run("s", "assess", .assess(item: "t_0", report: close.id, amount: 5000, reason: "Cover replacement"))
        try await s.run("s", "resolve", .resolve(report: close.id, resolution: "Restored", cost: 2000))
        let pay = MemberCCommand.payment(fine: "t_0_late", amount: 600)
        try await s.run("r", "pay", pay)
        try await s.run("r", "pay", pay)
        try await s.run("s", "confirm", .confirm("pay"))
        try await s.run("a", "waive", .waive(fine: "t_0_late", amount: 400, reason: "Exception"))
        do { try await s.run("off", "policy2", .policy(p)); fatalError("Inactive account") }
        catch LibraryError.inactiveAccount {}
        let data = try JSONSerialization.data(withJSONObject: ["seed":seed, "steps":s.steps, "issue":close.id])
        FileHandle.standardOutput.write(data)
    }
}
