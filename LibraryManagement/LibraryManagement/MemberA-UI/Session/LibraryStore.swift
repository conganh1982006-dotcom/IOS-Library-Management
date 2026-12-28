import SwiftUI
import Foundation
import CryptoKit

/// Toàn bộ dữ liệu và luật của app. Màn hình chỉ ĐỌC, muốn đổi phải gọi hàm.
/// Không có backend thì chạy dữ liệu mẫu. Có backend thì mỗi thay đổi hiện ngay trên màn hình,
/// được gửi lên server, rồi dữ liệu thật tải về thay chỗ. Server từ chối thì mọi thứ trở lại như cũ.
@Observable
final class LibraryStore {
    private(set) var me: Person?
    private(set) var people: [Person] = []
    private(set) var books: [LibraryBook] = []
    private(set) var directory = AuthorDirectory()
    private(set) var categories: [Category] = []
    private(set) var copies: [LibraryCopy] = []
    private(set) var loans: [Loan] = []
    private(set) var requests: [LibraryRequest] = []
    private(set) var fines: [Fine] = []
    private(set) var payments: [Payment] = []       // chỉ các khoản đang chờ xác nhận
    private(set) var past: [PastLoan] = []
    private(set) var mails: [LibraryMail] = []
    private(set) var basket: [String] = []          // id sách trong giỏ
    private(set) var ticked: Set<String> = []       // sách được tick để mượn lần này
    private(set) var rules = LibraryRules()
    private(set) var reports: [DamageReport] = []
    private(set) var saving = false
    private var session = UUID()


    /// Lệnh vừa gửi không thành công, RootView hiện hộp thoại.
    private(set) var problem: SyncProblem?
    @ObservationIgnored private let backend: (any LibraryBackend)?
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var changeCount = 0
    @ObservationIgnored private var waitingCount = 0

    var isConnected: Bool { backend != nil }

    init(backend: (any LibraryBackend)? = nil) {
        self.backend = backend
        if backend == nil { fillWithSamples() }
    }

    private func fillWithSamples() {
        people = SampleData.people
        books = SampleData.books
        let sampleAuthors = Set(books.map(\.author)).sorted().enumerated().map { index, name in
            Author(documentID: "sample-author-" + String(index), name: name, biography: nil,
                   nationality: nil, portraitUrl: nil, birthYear: nil, active: true)
        }
        directory = AuthorDirectory(sampleAuthors)
        categories = Set(books.map(\.category)).sorted().enumerated().map { index, name in
            Category(documentID: "sample-" + String(index), name: name, active: true)
        }
        for i in books.indices {
            let name = books[i].category
            let credit = books[i].author
            books[i].authorIDs = sampleAuthors.filter { $0.name == credit }.map(\.id)
            books[i].categoryID = categories.first { $0.name == name }?.id
        }
        for book in books { addCopies(SampleData.copyCounts[book.id] ?? 0, to: book) }
        loans = SampleData.loans
        for loan in loans { setStatus(.borrowed, of: loan.copyID) }
        for (id, status) in SampleData.brokenCopies { setStatus(status, of: id) }
        requests = SampleData.requests
        fines = SampleData.fines
        past = SampleData.past
    }

    // MARK: Đăng ký bạn đọc

    func requestVerification(email: String, password: String, createNew: Bool) async -> SignInProblem? {
        guard let backend else {
            return .server(t("Use the Firebase version to sign up.", "Hãy dùng bản Firebase để đăng ký."))
        }
        do {
            try await backend.requestVerification(email: email, password: password, createNew: createNew)
            return nil
        } catch {
            return error as? SignInProblem ?? .server(error.localizedDescription)
        }
    }

    // MARK: Đăng nhập

    /// Email quyết định role: server trả về hồ sơ có sẵn role của tài khoản đó.
    func signIn(email: String, password: String, newBorrowerName: String? = nil) async -> SignInProblem? {
        // Chờ ít nhất 1,3 giây để bút chì ở màn hình tải vẽ hết đường.
        let pencil = Task { try? await Task.sleep(for: .milliseconds(1300)) }
        do {
            guard let backend else {
                let person = try checkSample(email: email, password: password)
                _ = await pencil.value
                me = person
                return nil
            }
            let person = try await backend.signIn(email: email, password: password, newBorrowerName: newBorrowerName)
            let snapshot = try await backend.load(for: person)
            _ = await pencil.value
            me = person
            apply(snapshot)
            return nil
        } catch {
            backend?.signOut()
            return error as? SignInProblem ?? .server(error.localizedDescription)
        }
    }

    private func checkSample(email: String, password: String) throws -> Person {
        let clean = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard let person = SampleData.people.first(where: { $0.email == clean }) else { throw SignInProblem.unknownEmail }
        guard password == SampleData.password else { throw SignInProblem.wrongPassword }
        return person
    }

    func signOut() {
        session = UUID()
        me = nil
        basket = []
        ticked = []
        problem = nil
        guard let backend else { return }
        backend.signOut()
        apply(LibrarySnapshot())        // không để dữ liệu của người trước lại trên máy
    }

    // MARK: Đồng bộ với server

    /// Tải lại dữ liệu. Bỏ kết quả nếu trong lúc tải có thay đổi mới.
    func refresh() async {
        guard let backend, let person = me, waitingCount == 0 else { return }
        let seen = changeCount
        do {
            let snapshot = try await backend.load(for: person)
            if seen == changeCount, waitingCount == 0, me == person { apply(snapshot) }
        } catch {
            if me == person { problem = SyncProblem(message: error.localizedDescription) }
        }
    }

    func closeProblem() { problem = nil }

    // Member C: không sửa số tiền / tồn kho cục bộ trước khi Firestore xác nhận.
    // Tạo closure một lần, bấm thử lại sẽ dùng lại toàn bộ ID của thao tác.
    func commit(_ command: MemberCCommand, op: String = Validators.newID(),
                success: @escaping () -> Void = {}) {
        guard let backend, let me, !saving else { return }
        let job = backend.memberJob(command, op: op, by: me)
        submitManagement(job, person: me, sessionID: session, success: success)
    }

    private func submitManagement(_ job: @escaping LibraryJob, person: Person, sessionID: UUID,
                                  success: @escaping () -> Void) {
        guard me == person, sessionID == session, !saving else { return }
        saving = true
        changeCount += 1
        waitingCount += 1
        let previous = queue
        queue = Task {
            await previous?.value
            defer { saving = false }
            guard sessionID == session, me == person else { waitingCount -= 1; return }
            var failure: Error?
            do { try await job() } catch { failure = error }
            waitingCount -= 1
            guard sessionID == session, me == person else { return }
            if let failure {
                // Một form thêm sách có thể đã lưu một phần danh sách tác giả hoặc vài cuốn trước khi mất mạng.
                if let data = try? await backend?.load(for: person), sessionID == session { apply(data) }
                guard sessionID == session else { return }
                let retry = LibraryRetry { [weak self] in
                    self?.submitManagement(job, person: person, sessionID: sessionID, success: success)
                }
                problem = SyncProblem(message: failure.localizedDescription,
                                      retry: backend?.canRetry(failure) == true ? retry : nil)
            } else {
                do {
                    if let data = try await backend?.load(for: person), sessionID == session {
                        apply(data)
                        success()
                    }
                } catch {
                    guard sessionID == session else { return }
                    problem = SyncProblem(message: t("Saved. Refresh to see the latest data.",
                                                    "Đã lưu. Hãy tải lại dữ liệu để xem thay đổi."),
                        retry: LibraryRetry { [weak self] in Task { await self?.refresh() } })
                }
            }
        }
    }

    func savePolicy(_ draft: LibraryRules, success: @escaping () -> Void) {
        if !isConnected { rules = draft; success(); return }
        commit(.policy(LibrarySettings(loanDays: Int64(draft.loanDays), renewalDays: Int64(draft.renewalDays),
            tierDays: Int64(draft.firstStepDays), rateFirst: Int64(draft.firstStepFee),
            rateNext: Int64(draft.laterFee))), success: success)
    }

    private func send(_ change: LibraryChange) {
        guard let backend, let me else { return }
        run(backend.job(for: change, by: me), by: me)
    }

    /// Các lệnh chạy lần lượt. Thử lại dùng đúng lệnh cũ nên không bao giờ ghi hai lần.
    private func run(_ job: @escaping LibraryJob, by person: Person) {
        changeCount += 1
        waitingCount += 1
        let previous = queue
        let sessionID = session
        queue = Task {
            await previous?.value
            guard me == person, sessionID == session else { waitingCount -= 1; return }
            do {
                try await job()
                waitingCount -= 1
            } catch {
                waitingCount -= 1
                if me == person {
                    let retry = LibraryRetry { [weak self] in self?.run(job, by: person) }
                    problem = SyncProblem(message: error.localizedDescription,
                                          retry: backend?.canRetry(error) == true ? retry : nil)
                }
            }
            await refresh()
        }
    }

    private func apply(_ snapshot: LibrarySnapshot) {
        people = snapshot.people
        directory = AuthorDirectory(snapshot.authors)
        categories = snapshot.categories
        books = snapshot.books
        copies = snapshot.copies
        loans = snapshot.loans
        requests = snapshot.requests
        fines = snapshot.fines
        payments = snapshot.payments
        past = snapshot.past
        mails = snapshot.mails
        reports = snapshot.reports
        rules = snapshot.rules
        basket.removeAll { id in !shelfBooks.contains { $0.id == id } }
        ticked.formIntersection(basket)
    }

    // MARK: Tra cứu

    var myID: String { me?.id ?? "" }
    private var myAccount: String { me.map { $0.accountID.isEmpty ? $0.id : $0.accountID } ?? "" }
    var shelfBooks: [LibraryBook] { books.filter { !$0.isHidden } }
    var newRequests: [LibraryRequest] { requests.filter { !$0.isApproved } }
    var approvedRequests: [LibraryRequest] { requests.filter(\.isApproved) }
    var loansByDueDate: [Loan] { loans.sorted { $0.dueDate < $1.dueDate } }
    var lateLoans: [Loan] { loansByDueDate.filter(\.isLate) }
    var copiesToFix: [LibraryCopy] { copies.filter { $0.status == .damaged || $0.status == .underRepair } }
    var peopleWithDebt: [Person] { people.filter { settledDebt(of: $0.id) > 0 } }

    func person(_ id: String) -> Person {
        people.first { $0.id == id } ?? Person(id: id, name: id, email: "", role: .borrower)
    }

    func book(_ id: String) -> LibraryBook {
        books.first { $0.id == id }
            ?? LibraryBook(id: id, title: id, author: "", category: "", code: id, summary: "",
                           tint: ClothColor.blue.shades.tint, cover: .printed(cloth: .blue, emblem: .star))
    }

    func copies(of bookID: String) -> [LibraryCopy] { copies.filter { $0.bookID == bookID } }
    func freeCopies(of bookID: String) -> [LibraryCopy] { copies(of: bookID).filter { $0.status == .available } }
    func count(_ status: CopyStatus) -> Int { copies.filter { $0.status == status }.count }
    func loan(ofCopy id: String) -> Loan? { loans.first { $0.copyID == id } }

    func fee(for loan: Loan) -> Int { loan.terms.fee(daysLate: -loan.daysLeft) }

    /// Phí đã chốt mà chưa trả hết.
    func openFines(of personID: String) -> [Fine] { fines.filter { $0.personID == personID && $0.remaining > 0 } }
    func settledDebt(of personID: String) -> Int { openFines(of: personID).reduce(0) { $0 + $1.remaining } }
    /// Phí tạm tính của sách đang trễ, chưa trả sách.
    func runningFee(of personID: String) -> Int {
        loans.filter { $0.personID == personID }.reduce(0) { $0 + fee(for: $1) }
    }
    func debt(of personID: String) -> Int { settledDebt(of: personID) }

    // MARK: Giỏ sách

    /// Còn được mượn thêm mấy cuốn: 2 trừ sách đang giữ và sách đang chờ duyệt.
    var booksLeftToBorrow: Int {
        let held = loans.filter { $0.personID == myID }.count
        let waiting = requests.filter { $0.personID == myID }.reduce(0) { $0 + $1.bookIDs.count }
        return max(0, LibraryRules.maxBooks - held - waiting)
    }

    func addToBasket(_ book: LibraryBook) {
        guard !basket.contains(book.id), !freeCopies(of: book.id).isEmpty else { return }
        basket.append(book.id)
        if ticked.count < booksLeftToBorrow { ticked.insert(book.id) }
    }

    func removeFromBasket(_ bookID: String) {
        basket.removeAll { $0 == bookID }
        ticked.remove(bookID)
    }

    func canTick(_ bookID: String) -> Bool {
        ticked.contains(bookID) || (ticked.count < booksLeftToBorrow && !freeCopies(of: bookID).isEmpty)
    }

    func toggleTick(_ bookID: String) {
        guard canTick(bookID) else { return }
        if ticked.remove(bookID) == nil { ticked.insert(bookID) }
    }

    func sendRequest() {
        let picked = basket.filter(ticked.contains)
        guard !picked.isEmpty, picked.count <= booksLeftToBorrow else { return }
        requests.append(LibraryRequest(personID: myID, bookIDs: picked, askedOn: .now))
        basket.removeAll(where: ticked.contains)
        ticked = []
        send(.submit(bookIDs: picked))
    }

    func cancel(_ request: LibraryRequest) {
        take(request)
        send(.cancel(request))
    }

    private func take(_ request: LibraryRequest) { requests.removeAll { $0.id == request.id } }

    func close(_ mail: LibraryMail) {
        mails.removeAll { $0.id == mail.id }
        backend?.markRead(mail)
    }

    // MARK: Nhân viên

    /// Duyệt CHƯA phải là cho mượn: yêu cầu chuyển sang tab Hand over.
    func approve(_ request: LibraryRequest) {
        guard let index = requests.firstIndex(where: { $0.id == request.id }) else { return }
        requests[index].approvedOn = .now
        send(.approve(request))
    }

    func reject(_ request: LibraryRequest, mail text: String) {
        take(request)
        if isConnected {
            send(.reject(request, reason: text))        // người mượn đọc lý do trong My Loans
        } else {
            remind(request.personID, text)
        }
    }

    func remind(_ personID: String, _ text: String) {
        mails.append(LibraryMail(personID: personID, text: text))
    }

    /// Giao sách: mỗi cuốn trong yêu cầu đi với đúng một Copy ID.
    func handOver(_ request: LibraryRequest, copyIDs: [String]) {
        guard copyIDs.count == request.bookIDs.count, Set(copyIDs).count == copyIDs.count else { return }
        for (bookID, copyID) in zip(request.bookIDs, copyIDs) {
            setStatus(.borrowed, of: copyID)
            loans.append(Loan(id: copyID, personID: request.personID, bookID: bookID, copyID: copyID,
                              dueDate: .inDays(rules.loanDays), terms: rules))
        }
        take(request)
        send(.handOver(request, copyIDs: copyIDs))
    }

    /// `reason` bắt buộc khi trả hỏng.
    func close(_ loan: Loan, as ending: PastLoan.Ending, reason: String? = nil) {
        guard loans.contains(where: { $0.id == loan.id }) else { return }
        loans.removeAll { $0.id == loan.id }
        setStatus(ending == .returned ? .available : ending == .damaged ? .damaged : .lost, of: loan.copyID)
        past.insert(PastLoan(personID: loan.personID, bookID: loan.bookID, ending: ending, closedOn: .now), at: 0)
        if loan.isLate {
            fines.append(Fine(personID: loan.personID, bookID: loan.bookID, amount: fee(for: loan),
                              daysLate: -loan.daysLeft, closedOn: .now))
        }
        send(.close(loan, ending, reason: reason))
    }

    func newDueDate(for loan: Loan) -> Date {
        Calendar.current.date(byAdding: .day, value: loan.terms.renewalDays, to: loan.dueDate) ?? loan.dueDate
    }

    func renew(_ loan: Loan) {
        guard !loan.isLate, let index = loans.firstIndex(where: { $0.id == loan.id }) else { return }
        loans[index].dueDate = newDueDate(for: loan)
        send(.renew(loan))
    }

    func move(_ copy: LibraryCopy, to status: CopyStatus) {
        guard copy.status != .borrowed, copy.status != .lost else { return }
        setStatus(status, of: copy.id)
    }

    // MARK: Trả tiền phạt

    func pendingPayment(for fine: Fine) -> Payment? { payments.first { $0.fineID == fine.id } }
    func fine(of payment: Payment) -> Fine? { fines.first { $0.id == payment.fineID } }
    /// Người tạo khoản trả không được tự xác nhận.
    func canConfirm(_ payment: Payment) -> Bool { payment.startedBy != myAccount }
    var paymentsToConfirm: [Payment] { payments.filter(canConfirm) }

    /// Tạo khoản trả đang chờ. Nợ vẫn giữ nguyên.
    func startPayment(for fine: Fine, amount: Int, success: @escaping () -> Void = {}) {
        guard amount > 0, amount <= fine.remaining, pendingPayment(for: fine) == nil else { return }
        if isConnected {
            // Cùng khoản và cùng số đã trả dùng một mã PENDING chung trên các thiết bị.
            let token = Data((fine.id + "-" + String(fine.paid)).utf8)
            let key = SHA256.hash(data: token).map { String(format: "%02x", $0) }.joined()
            commit(.payment(fine: fine.id, amount: Int64(amount)), op: key, success: success)
            return
        }
        payments.append(Payment(fineID: fine.id, personID: fine.personID, amount: amount, startedBy: myAccount))
        success()
    }

    /// Đã nhận tiền: lúc này nợ mới giảm.
    func confirm(_ payment: Payment, success: @escaping () -> Void = {}) {
        guard canConfirm(payment), let index = fines.firstIndex(where: { $0.id == payment.fineID }) else { return }
        if isConnected { commit(.confirm(payment.id), success: success); return }
        fines[index].paid += min(payment.amount, fines[index].remaining)
        drop(payment)
        success()
    }

    func drop(_ payment: Payment) { payments.removeAll { $0.id == payment.id } }

    /// Chỉ chạy trên mẫu offline. Khi có Firebase, miễn giảm riêng từng khoản và lưu lý do.
    func clearDebt(of personID: String, reason: String) {
        guard !isConnected, !reason.isEmpty else { return }
        for index in fines.indices where fines[index].personID == personID {
            fines[index].waived += fines[index].remaining
        }
        payments.removeAll { $0.personID == personID }
    }

    // MARK: Quản lý sách

    func canHide(_ book: LibraryBook) -> Bool {
        !loans.contains { $0.bookID == book.id } && !requests.contains { $0.bookIDs.contains(book.id) }
    }

    func setHidden(_ hidden: Bool, _ book: LibraryBook) {
        if isConnected {
            if !hidden || canHide(book) { commit(.visibility(book: book.id, hidden: hidden)) }
            return
        }
        guard let index = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[index].isHidden = hidden
        if hidden { removeFromBasket(book.id) }
    }

    func saveAuthor(_ existing: Author?, name: String, year: Int64?, success: @escaping (String) -> Void) {
        let clean = CategoryName.clean(existing?.name ?? name)
        guard me?.role == .admin, !saving, !clean.isEmpty, clean.unicodeScalars.count <= 255 else { return }
        if let year, !(1...CatalogService.currentYear).contains(year) { return }
        let id = existing?.id ?? ("au-" + Validators.newID())
        if isConnected {
            if let existing {
                commit(.updateBirthYear(id: id, previous: existing.birthYear, year: year)) { success(id) }
            } else {
                commit(.createAuthor(id: id, name: clean, birthYear: year)) { success(id) }
            }
        } else {
            let row = Author(documentID: id, name: clean, biography: existing?.biography,
                             nationality: existing?.nationality, portraitUrl: existing?.portraitUrl,
                             birthYear: year, active: true)
            directory = AuthorDirectory(directory.active.filter { $0.id != id } + [row])
            for index in books.indices {
                books[index].author = directory.byline(books[index].authorIDs)
            }
            success(id)
        }
    }

    var activeCategories: [Category] {
        categories.filter { $0.active && !$0.id.isEmpty && !CategoryName.clean($0.name).isEmpty }.sorted {
            let a = BookCategory.label($0.name), b = BookCategory.label($1.name)
            return a == b ? $0.id < $1.id : a.localizedStandardCompare(b) == .orderedAscending
        }
    }

    func categoryOptions(_ query: String) -> [Category] {
        let key = CategoryName.clean(query)
        return activeCategories.filter { key.isEmpty || $0.name.localizedStandardContains(key)
            || BookCategory.label($0.name).localizedStandardContains(key) }
    }

    func categoryLabel(_ item: Category) -> String {
        let label = BookCategory.label(item.name)
        let duplicate = categories.contains {
            $0.active && $0.id != item.id && CategoryName.key($0.name) == CategoryName.key(item.name)
        }
        return duplicate ? label + " · #" + item.id : label
    }

    func categoryProblem(_ name: String) -> String? {
        let clean = CategoryName.clean(name)
        guard !clean.isEmpty else { return t("Enter a category name.", "Nhập tên thể loại.") }
        guard clean.unicodeScalars.count <= 255 else {
            return t("Use up to 255 characters.", "Tối đa 255 ký tự.")
        }
        let key = CategoryName.key(clean)
        if let match = categories.first(where: { CategoryName.key($0.name) == key }) {
            return match.active ? t("This category already exists.", "Thể loại này đã có.")
                : t("This name is used by an inactive category.", "Tên này đã thuộc một thể loại ngừng sử dụng.")
        }
        return nil
    }

    func createCategory(_ name: String, success: @escaping (String) -> Void) {
        guard me?.role == .admin, !saving, categoryProblem(name) == nil else { return }
        let clean = CategoryName.clean(name)
        let digest = SHA256.hash(data: Data(CategoryName.key(clean).utf8))
        let id = "cat-" + digest.map { String(format: "%02x", $0) }.joined()
        if isConnected {
            commit(.createCategory(id: id, name: clean)) { success(id) }
        } else {
            categories.append(Category(documentID: id, name: clean, active: true))
            success(id)
        }
    }

    func save(_ book: LibraryBook, newCopies: Int, originalAuthorIDs: [String] = []) {
        guard me?.role == .admin, !saving else { return }
        guard directory.canUse(book.authorIDs) else {
            problem = SyncProblem(message: t("Choose active authors.", "Hãy chọn tác giả đang dùng."))
            return
        }
        guard let categoryID = book.categoryID, activeCategories.contains(where: { $0.id == categoryID }) else {
            problem = SyncProblem(message: t("Choose an active category.", "Hãy chọn thể loại đang dùng."))
            return
        }
        if isConnected {
            let old = books.first { $0.id == book.id }
            let edit = MCBookEdit(id: old?.id ?? book.code, title: book.title,
                authorIDs: book.authorIDs, originalAuthorIDs: originalAuthorIDs,
                categoryID: categoryID,
                synopsis: old?.summary == book.summary ? nil : book.summary,
                isNew: old == nil, copies: newCopies)
            commit(.catalog(edit))
            return
        }
        if let index = books.firstIndex(where: { $0.id == book.id }) {
            books[index] = book
        } else {
            books.append(book)
        }
        addCopies(newCopies, to: book)
    }

    /// Mã sách mới: 3 chữ đầu của thể loại + số, ví dụ "Vật lý" -> VAT0105.
    func newCode(for category: String) -> String {
        let plain = category.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "D")
        let letters = plain.uppercased().filter { $0.isASCII && $0.isLetter }.prefix(3)
        let prefix = String(letters).padding(toLength: 3, withPad: "X", startingAt: 0)
        var n = 100 + books.count
        while books.contains(where: { $0.id == prefix + String(format: "%04d", n) }) { n += 1 }
        return prefix + String(format: "%04d", n)
    }

    private func addCopies(_ number: Int, to book: LibraryBook) {
        guard number > 0 else { return }
        let start = copies(of: book.id).count
        for n in (start + 1)...(start + number) {
            copies.append(LibraryCopy(id: "\(book.code)-" + String(format: "%03d", n), bookID: book.id))
        }
    }

    private func setStatus(_ status: CopyStatus, of copyID: String) {
        guard let index = copies.firstIndex(where: { $0.id == copyID }) else { return }
        copies[index].status = status
    }
}
