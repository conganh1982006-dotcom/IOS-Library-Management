import FirebaseAuth
import FirebaseFirestore
import Foundation

/// Nối UI của Member A với Firebase. Phần ĐỌC nằm ở đây, ghi lưu thông qua B và nghiệp vụ quản lý qua C.
final class FirebaseBackend: LibraryBackend {
    private var db: Firestore { Firestore.firestore() }
    private let readMailsKey = "library.readMails"

    // MARK: Đăng nhập

    func signIn(email: String, password: String, newBorrowerName: String?) async throws -> Person {
        let account: FirebaseAuth.User
        do {
            let clean = email.trimmingCharacters(in: .whitespacesAndNewlines)
            account = try await Auth.auth().signIn(withEmail: clean, password: password).user
        } catch {
            throw signInProblem(error)
        }

        let uid = account.uid
        let ref = db.document("users/" + uid)
        var profile = try await ref.getDocument(source: .server)
        if !profile.exists {
            // Chỉ đăng ký khi chưa có hồ sơ. Không sửa quyền hoặc thẻ của tài khoản cũ.
            guard account.isEmailVerified else { throw SignInProblem.verifyEmail }
            guard let newBorrowerName else { throw SignInProblem.setupRequired }
            try await createReaderCard(uid: uid, name: newBorrowerName)
            profile = try await ref.getDocument(source: .server)
        }
        let user = try profile.data(as: UserRow.self)
        if let prefs = profile.data()?["preferences"] as? [String: Any], user.active {
            if let dark = prefs["darkMode"] as? Bool { Look.shared.isDark = dark }
            if let lang = prefs["language"] as? String { Look.shared.language = lang == "vi" ? .vietnamese : .english }
        }
        guard user.active, let role = AppRole(rawValue: user.role) else {
            throw SignInProblem.server(t("This account is turned off.", "Tài khoản này đang bị khóa."))
        }
        guard role == .borrower else {
            return Person(id: role.rawValue, name: user.displayName ?? role.label, email: email, role: role, accountID: uid)
        }
        guard let borrowerID = user.borrowerId else {
            throw SignInProblem.server(t("This account is not linked to a borrower.",
                                         "Tài khoản này chưa gắn với người mượn nào."))
        }
        let borrower = try await db.document("borrowers/" + borrowerID).getDocument(source: .server)
        let name = borrower.data()?["displayName"] as? String ?? user.displayName ?? borrowerID
        return Person(id: borrowerID, name: name, email: email, role: role, accountID: uid)
    }

    func signOut() { try? Auth.auth().signOut() }

    private func signInProblem(_ error: any Error) -> SignInProblem {
        switch AuthErrorCode(rawValue: (error as NSError).code) {
        case .userNotFound: .unknownEmail
        case .wrongPassword: .wrongPassword
        case .invalidCredential, .invalidEmail: .wrongEmailOrPassword
        case .networkError: .noConnection
        default: .server(error.localizedDescription)
        }
    }

    // MARK: Đăng ký bạn đọc

    func requestVerification(email: String, password: String, createNew: Bool) async throws {
        let clean = email.trimmingCharacters(in: .whitespacesAndNewlines)
        // Auth tự đăng nhập sau createUser. Chưa vào app cho đến khi đăng nhập và tải đủ hồ sơ.
        defer { signOut() }
        let account: FirebaseAuth.User
        do {
            if createNew {
                account = try await Auth.auth().createUser(withEmail: clean, password: password).user
            } else {
                account = try await Auth.auth().signIn(withEmail: clean, password: password).user
            }
        } catch {
            switch AuthErrorCode(rawValue: (error as NSError).code) {
            case .emailAlreadyInUse:
                throw SignInProblem.server(t("Try signing in to continue registration or use a different email.",
                                              "Hãy đăng nhập để tiếp tục đăng ký hoặc dùng email khác."))
            case .weakPassword:
                throw SignInProblem.server(t("Choose a stronger password.", "Vui lòng dùng mật khẩu mạnh hơn."))
            default:
                throw signInProblem(error)
            }
        }
        guard !account.isEmailVerified else { throw SignInProblem.setupRequired }
        do {
            try await account.sendEmailVerification()
        } catch {
            // Tài khoản Auth có thể đã tồn tại. Không gọi createUser lại.
            throw SignInProblem.server(t("Could not send the link. Sign in and use Resend after a short wait.",
                                          "Chưa gửi được thư. Hãy đăng nhập và chọn Gửi lại sau ít phút."))
        }
    }

    private func createReaderCard(uid: String, name: String) async throws {
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !displayName.isEmpty, displayName.unicodeScalars.count <= 80 else {
            throw SignInProblem.server(t("Enter a name of 1–80 characters.", "Họ tên cần từ 1 đến 80 ký tự."))
        }
        guard Auth.auth().currentUser?.uid == uid else { throw SignInProblem.wrongEmailOrPassword }
        let key = "reg-" + uid
        let batch = db.batch()
        batch.setData([
            "role": "BORROWER", "active": true, "displayName": displayName, "borrowerId": key
        ], forDocument: db.collection("users").document(uid))
        batch.setData([
            "uid": uid, "displayName": displayName, "active": true, "lastOp": key
        ], forDocument: db.collection("borrowers").document(key))
        batch.setData([
            "action": "REGISTER", "actorUid": uid, "targetId": key,
            "createdAt": FieldValue.serverTimestamp(), "note": NSNull(),
            "beforeDue": NSNull(), "afterDue": NSNull()
        ], forDocument: db.collection("auditLogs").document(key))
        do {
            try await batch.commit()
        } catch {
            throw SignInProblem.server(t("Card not confirmed. Sign in again. If this continues, ask staff to check registration.",
                                          "Chưa xác nhận được thẻ. Hãy đăng nhập lại. Nếu vẫn lỗi, nhờ thủ thư kiểm tra đăng ký."))
        }
    }

    // MARK: Đọc

    func load(for person: Person) async throws -> LibrarySnapshot {
        var rows = FirestoreRows()
        rows.books = try await read(db.collection("books"))
        rows.authors = try await read(db.collection("authors"))
        rows.categories = try await read(db.collection("categories"))
        rows.policy = try await db.document("settings/default").getDocument(source: .server).data(as: LoanPolicy.self)

        // Rules chỉ cho người mượn đọc cuốn có sẵn và giao dịch của chính họ.
        let isBorrower = person.role == .borrower
        let copies = db.collection("copies")
        rows.copies = try await read(isBorrower ? copies.whereField("status", isEqualTo: "AVAILABLE") : copies)
        if !isBorrower { rows.borrowers = try await read(db.collection("borrowers")) }

        func mine(_ name: String) -> Query {
            let collection = db.collection(name)
            return isBorrower ? collection.whereField("borrowerId", isEqualTo: person.id) : collection
        }
        rows.requests = try await read(mine("borrowRequests"))
        rows.items = try await read(mine("loanItems"))
        rows.tickets = try await read(mine("loanTickets"))
        rows.fines = try await read(mine("fines"))
        rows.payments = try await read(mine("finePayments"))

        var snapshot = rows.snapshot(for: person, readMails: readMails)
        if isBorrower {
            snapshot.people = [person]
        } else {
            let documents = try await db.collection("damageReports").getDocuments(source: .server)
            snapshot.reports = try documents.documents.map {
                try DamageReport(id: $0.documentID, fields: FirestoreStore.decode($0.data()))
            }.sorted { $0.id < $1.id }
        }
        return snapshot
    }

    private func read<Row: LMSRow>(_ query: Query) async throws -> [Row] {
        try await query.getDocuments(source: .server).documents.map { document in
            var row = try document.data(as: Row.self)
            row.documentID = document.documentID
            return row
        }
    }

    // MARK: Ghi

    func job(for change: LibraryChange, by person: Person) -> LibraryJob {
        // Tạo LoanCommand đúng một lần. Thử lại dùng cùng mã nên LibraryService nhận ra lệnh đã ghi.
        let command = LoanCommand(uid: person.accountID, action: action(for: change, by: person))
        return {
            try await LibraryService(uid: person.accountID).execute(command)
        }
    }

    private func action(for change: LibraryChange, by person: Person) -> LoanAction {
        switch change {
        case .submit(let bookIDs):
            .submit(borrower: person.id, books: bookIDs)
        case .cancel(let request):
            .decide(request: request.id, decision: .cancel, reason: nil)
        case .approve(let request):
            .decide(request: request.id, decision: .approve, reason: nil)
        case .reject(let request, let reason):
            .decide(request: request.id, decision: .reject, reason: reason)
        case .handOver(let request, let copyIDs):
            .checkout(borrower: request.personID, books: request.bookIDs, copies: copyIDs, request: request.id)
        case .renew(let loan):
            .renew(item: loan.id, expectedDue: LibraryDay.number(loan.dueDate))
        case .close(let loan, let ending, let reason):
            .close(items: [loan.id], mode: ending == .lost ? .lost : ending == .damaged ? .damaged : .clean,
                   reason: ending == .damaged ? reason : nil)
        }
    }

    func memberJob(_ command: MemberCCommand, op: String, by person: Person) -> LibraryJob {
        let uid = person.accountID
        return {
            guard !uid.isEmpty, Auth.auth().currentUser?.uid == uid else { throw LibraryError.notSignedIn }
            try await command.execute(store: FirestoreStore(), uid: uid, op: op)
        }
    }

    func canRetry(_ error: any Error) -> Bool {
        !(error is LoanProblem) && !(error is LibraryError)
    }

    // MARK: Lời nhắn đã đọc, chỉ nhớ trên máy này

    private var readMails: Set<String> { Set(UserDefaults.standard.stringArray(forKey: readMailsKey) ?? []) }

    func markRead(_ mail: LibraryMail) {
        UserDefaults.standard.set(Array(readMails.union([mail.id])), forKey: readMailsKey)
    }
}
