import FirebaseAuth
import FirebaseFirestore
import Foundation

@MainActor
final class LibraryService {
    let uid: String
    private let db = Firestore.firestore()
    init(uid: String) { self.uid = uid }

    private func session() throws {
        guard Auth.auth().currentUser?.uid == uid else { throw LoanProblem.session }
    }
    private func document(_ path: String) async throws -> DocumentSnapshot {
        try session()
        let result = try await db.document(path).getDocument(source: .server)
        try session()
        guard !result.metadata.hasPendingWrites else { throw LoanProblem.stale }
        return result
    }
    private nonisolated static func decode<T: LMSRow>(_ snapshot: DocumentSnapshot, as: T.Type) throws -> T {
        var row = try snapshot.data(as: T.self)
        row.documentID = snapshot.documentID
        return row
    }
    private func row<T: LMSRow>(_ path: String) async throws -> T {
        let snapshot = try await document(path)
        return try Self.decode(snapshot, as: T.self)
    }
    private func rows<T: LMSRow>(_ query: Query) async throws -> [T] {
        try session()
        let result = try await query.getDocuments(source: .server)
        try session()
        guard !result.metadata.hasPendingWrites else { throw LoanProblem.stale }
        return try result.documents.map { try Self.decode($0, as: T.self) }
    }
    func account() async throws -> LibraryAccount {
        let profile = try await document("users/" + uid).data(as: LibraryAccount.self)
        guard profile.active, profile.staff || (profile.role == "BORROWER" && profile.borrowerId != nil)
        else { throw LoanProblem.session }
        return profile
    }

    // Load once and search locally. Keep the AVAILABLE constraint for borrower Rules.
    func catalog() async throws -> Catalog {
        let books: [Book] = try await rows(db.collection("books").whereField("active", isEqualTo: true))
        let authors: [Author] = try await rows(db.collection("authors"))
        let categories: [Category] = try await rows(db.collection("categories"))
        let copies: [BookCopy] = try await rows(
            db.collection("copies").whereField("status", isEqualTo: "AVAILABLE"))
        return Catalog(books: books, authors: authors, categories: categories, copies: copies)
    }

    func requests(borrower: String? = nil) async throws -> [BorrowRequest] {
        let user = try await account()
        var query: Query = db.collection("borrowRequests")
        if let id = borrower ?? (user.staff ? nil : user.borrowerId) {
            try user.authorize(id)
            query = query.whereField("borrowerId", isEqualTo: id)
        }
        let result: [BorrowRequest] = try await rows(query)
        return result.sorted { $0.createdAt > $1.createdAt }
    }

    func history(borrower: String) async throws -> LoanHistory {
        let user = try await account()
        try user.authorize(borrower)
        let items: [LoanItem] = try await rows(
            db.collection("loanItems").whereField("borrowerId", isEqualTo: borrower))
        var tickets: [String: LoanTicket] = [:]
        for id in Set(items.map(\.ticketId)) {
            let ticket: LoanTicket = try await row("loanTickets/" + id)
            guard ticket.borrowerId == borrower else { throw LoanProblem.data }
            tickets[id] = ticket
        }
        let fines = try await db.collection("fines").whereField("borrowerId", isEqualTo: borrower)
            .getDocuments(source: .server)
        try session()
        guard !fines.metadata.hasPendingWrites else { throw LoanProblem.stale }
        let balances = try fines.documents.map { try $0.data(as: LoanFine.self).balance }
        let sorted = items.sorted {
            let a = tickets[$0.ticketId]?.issuedDay ?? 0
            let b = tickets[$1.ticketId]?.issuedDay ?? 0
            return a == b ? $0.id < $1.id : a > b
        }
        return LoanHistory(
            items: sorted, tickets: tickets, outstandingVnd: balances.reduce(0, +),
            today: LibraryDay.number())
    }

    private func checkBorrower(_ id: String, books: [String]) async throws {
        let borrower = try await document("borrowers/" + id)
        guard borrower.data()?["active"] as? Bool == true else { throw LoanProblem.forbidden }
        for key in Set(books) {
            let book = try await document("books/" + key)
            guard book.data()?["active"] as? Bool == true else { throw LoanProblem.stock }
        }
    }

    // Reconcile immutable receipts after a lost response without issuing a new command.
    private func committed(_ cmd: LoanCommand) async throws -> Bool {
        var found = 0
        for receipt in cmd.receipts {
            if let data = try await document("auditLogs/" + receipt.id).data() {
                try receipt.verify(data, actor: uid)
                found += 1
            }
        }
        if found == 0 { return false }
        guard found == cmd.receipts.count else { throw LoanProblem.stale }
        switch cmd.action {
        case .submit(let b, let books):
            let r: BorrowRequest = try await row("borrowRequests/" + cmd.id)
            guard r.borrowerId == b, r.bookIds == books, r.createdBy == uid else { throw LoanProblem.stale }
        case .checkout(let b, let books, let copies, let request):
            let t: LoanTicket = try await row("loanTickets/" + cmd.id)
            guard t.borrowerId == b, t.issuedBy == uid, t.copyIds == copies, t.bookIds == books,
                t.requestId == request
            else { throw LoanProblem.stale }
        default: break
        }
        return true
    }

    @discardableResult
    func execute(_ cmd: LoanCommand) async throws -> String {
        guard cmd.uid == uid else { throw LoanProblem.session }
        try cmd.validate()
        let user = try await account()
        if try await committed(cmd) { return cmd.id }
        do {
            if case .renew(let id, _) = cmd.action {
                guard user.staff else { throw LoanProblem.forbidden }
                try await renew(cmd, id: id)
            } else {
                let changes = try await prepare(cmd, user)
                try session()
                let batch = db.batch()
                for change in changes {
                    let ref = db.document(change.path)
                    if change.update {
                        batch.updateData(change.data, forDocument: ref)
                    } else {
                        batch.setData(change.data, forDocument: ref)
                    }
                }
                try await batch.commit()
            }
        } catch {
            let original = error
            if (try? await committed(cmd)) != true { throw original }
        }
        try session()
        return cmd.id
    }

    private func prepare(_ cmd: LoanCommand, _ user: LibraryAccount) async throws -> [LoanWrite] {
        let plan = LoanPlan(command: cmd, today: LibraryDay.number(), timestamp: FieldValue.serverTimestamp())
        switch cmd.action {
        case .submit(let b, let books):
            try user.authorize(b)
            try await checkBorrower(b, books: books)
            return try plan.submit()
        case .decide(let id, let decision, _):
            let request: BorrowRequest = try await row("borrowRequests/" + id)
            try user.authorize(request.borrowerId)
            guard user.staff || decision == .cancel else { throw LoanProblem.forbidden }
            return try plan.decide(request)
        case .checkout(let b, let books, let copies, let request):
            guard user.staff else { throw LoanProblem.forbidden }
            try await checkBorrower(b, books: books)
            var approved: BorrowRequest?
            if let request {
                let value: BorrowRequest = try await row("borrowRequests/" + request)
                approved = value
            }
            var scans: [BookCopy] = []
            for id in copies { scans.append(try await row("copies/" + id)) }
            guard let policy = try await document("settings/default").data() else { throw LoanProblem.data }
            return try plan.checkout(scans: scans, approved: approved, policy: policy)
        case .close(let ids, _, _):
            guard user.staff else { throw LoanProblem.forbidden }
            var items: [LoanItem] = []
            var copies: [BookCopy] = []
            var tickets: [String: LoanTicket] = [:]
            for id in ids {
                let item: LoanItem = try await row("loanItems/" + id)
                items.append(item)
                copies.append(try await row("copies/" + item.copyId))
                if tickets[item.ticketId] == nil {
                    let ticket: LoanTicket = try await row("loanTickets/" + item.ticketId)
                    tickets[item.ticketId] = ticket
                }
            }
            return try plan.close(items, tickets: tickets, copies: copies)
        case .renew: throw LoanProblem.invalid
        }
    }

    private func renew(_ cmd: LoanCommand, id: String) async throws {
        try session()
        let store = db
        _ = try await store.runTransaction { tx, errorPointer -> Any? in
            do {
                let receipt = store.document("auditLogs/" + cmd.id)
                if let prior = try tx.getDocument(receipt).data() {
                    try cmd.receipts[0].verify(prior, actor: cmd.uid)
                    return NSNumber(value: true)
                }
                let item = try Self.decode(
                    tx.getDocument(store.document("loanItems/" + id)), as: LoanItem.self)
                let ref = store.document("loanTickets/" + item.ticketId)
                let ticket = try Self.decode(tx.getDocument(ref), as: LoanTicket.self)
                let plan = LoanPlan(
                    command: cmd, today: LibraryDay.number(), timestamp: FieldValue.serverTimestamp())
                for write in try plan.renew(item, ticket: ticket) {
                    let target = store.document(write.path)
                    if write.update {
                        tx.updateData(write.data, forDocument: target)
                    } else {
                        tx.setData(write.data, forDocument: target)
                    }
                }
                return NSNumber(value: true)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }
}
