import Foundation

// Các document Firestore mà Member B chưa có struct, chỉ lấy field UI cần.

nonisolated struct UserRow: Decodable {
    let role: String
    let active: Bool
    let borrowerId, displayName: String?
}

nonisolated struct BorrowerRow: LMSRow {
    var documentID: String?
    let displayName: String
    let active: Bool?
    let phone: String?
}

nonisolated struct FineRow: LMSRow {
    var documentID: String?
    let borrowerId, loanItemId: String
    let originalVnd, paidVnd, waivedVnd: Int64
    let assessedAt: Date
    let kind, reason: String?
}

nonisolated struct PaymentRow: LMSRow {
    var documentID: String?
    let fineId, borrowerId, state, initiatedBy: String
    let amountVnd: Int64
}

/// Kết quả thô của một lần tải.
struct FirestoreRows {
    var borrowers: [BorrowerRow] = []
    var books: [Book] = []
    var authors: [Author] = []
    var categories: [Category] = []
    var copies: [BookCopy] = []
    var requests: [BorrowRequest] = []
    var items: [LoanItem] = []
    var tickets: [LoanTicket] = []
    var fines: [FineRow] = []
    var payments: [PaymentRow] = []
    var policy: LoanPolicy?

    // MARK: Đổi sang struct của UI

    func snapshot(for me: Person, readMails: Set<String>) -> LibrarySnapshot {
        let itemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let ticketsByID = Dictionary(uniqueKeysWithValues: tickets.map { ($0.id, $0) })
        let currentRules = policy.map { LibraryRules($0) } ?? LibraryRules()

        var result = LibrarySnapshot()
        result.rules = currentRules
        result.people = borrowers.map { Person(id: $0.id, name: $0.displayName, email: "", role: .borrower, phone: $0.phone, cardActive: $0.active ?? true) }
        result.authors = authors
        result.categories = categories
        result.books = uiBooks()
        result.copies = copies.compactMap { copy in
            // Cuốn đã thanh lý (RETIRED) không còn trong kho nên không hiện.
            CopyStatus(rawValue: copy.status).map { LibraryCopy(id: copy.id, bookID: copy.bookId, status: $0,
                shelf: copy.shelfLocation, barcode: copy.barcode, grade: copy.conditionGrade) }
        }
        .sorted { $0.id < $1.id }

        result.loans = items.filter { $0.state == "ACTIVE" }.map { item in
            Loan(id: item.id, personID: item.borrowerId, bookID: item.bookId, copyID: item.copyId,
                 dueDate: Date(libraryDay: item.dueDay),
                 terms: ticketsByID[item.ticketId].map { LibraryRules($0.policy) } ?? currentRules)
        }
        result.past = items.filter { $0.state != "ACTIVE" }
            .sorted { ($0.closedDay ?? 0) > ($1.closedDay ?? 0) }
            .map { item in
                PastLoan(id: item.id, personID: item.borrowerId, bookID: item.bookId,
                         ending: item.closeMode == "LOST" ? .lost : item.closeMode == "RETURN_DAMAGED" ? .damaged : .returned,
                         closedOn: Date(libraryDay: item.closedDay ?? item.dueDay), copyID: item.copyId)
            }

        result.requests = requests.filter { $0.status == "PENDING" || $0.status == "APPROVED" }
            .sorted { $0.createdAt < $1.createdAt }
            .map { request in
                LibraryRequest(id: request.id, personID: request.borrowerId, bookIDs: request.bookIds,
                               askedOn: request.createdAt,
                               approvedOn: request.status == "APPROVED" ? request.handledAt ?? request.createdAt : nil)
            }
        // Lý do từ chối hiện thành "mail từ thư viện" của người mượn.
        if me.role == .borrower {
            result.mails = requests.filter { $0.status == "REJECTED" && !readMails.contains($0.id) }
                .compactMap { request in
                    request.rejectionReason.map { LibraryMail(id: request.id, personID: request.borrowerId, text: $0) }
                }
        }

        result.fines = fines.sorted { $0.assessedAt < $1.assessedAt }.map { fine in
            let item = itemsByID[fine.loanItemId]
            let late = item.map { ($0.closedDay ?? $0.dueDay) - $0.dueDay } ?? 0
            return Fine(id: fine.id, personID: fine.borrowerId, bookID: item?.bookId ?? "",
                        amount: Int(fine.originalVnd), paid: Int(fine.paidVnd), waived: Int(fine.waivedVnd),
                        daysLate: Int(max(0, late)), closedOn: fine.assessedAt,
                        kind: fine.kind ?? "OVERDUE", reason: fine.reason ?? "")
        }
        result.payments = payments.filter { $0.state == "PENDING" }.map { payment in
            Payment(id: payment.id, fineID: payment.fineId, personID: payment.borrowerId,
                    amount: Int(payment.amountVnd), startedBy: payment.initiatedBy)
        }
        return result
    }

    private func uiBooks() -> [LibraryBook] {
        let directory = AuthorDirectory(authors)
        let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        return books.sorted { $0.titleKey < $1.titleKey }.map { book in
            // 5 cuốn trong seed đã có bìa vẽ sẵn, và tóm tắt dự phòng khi synopsis còn trống.
            let known = SampleData.books.first { $0.code == book.id }
            let cloth = ClothColor.allCases[book.id.stableNumber % ClothColor.allCases.count]
            let emblem = Emblem.allCases[book.id.stableNumber / 7 % Emblem.allCases.count]
            return LibraryBook(id: book.id, title: book.title,
                               author: directory.byline(book.authorIds), authorIDs: book.authorIds,
                               category: book.categoryId.flatMap { categoryNames[$0] } ?? "Other",
                               categoryID: book.categoryId, code: book.id,
                               summary: book.synopsis ?? known?.summary ?? "",
                               summaryVi: book.synopsis == nil ? known?.summaryVi ?? "" : "",
                               tint: known?.tint ?? cloth.shades.tint,
                               cover: known?.cover ?? .printed(cloth: cloth, emblem: emblem),
                               isHidden: !book.active)
        }
    }
}

extension LibraryRules {
    init(_ policy: LoanPolicy) {
        self.init(loanDays: Int(policy.loanDays), renewalDays: Int(policy.renewalDays),
                  firstStepDays: Int(policy.tierDays), firstStepFee: Int(policy.rateFirst),
                  laterFee: Int(policy.rateNext))
    }
}

extension Date {
    /// Firestore lưu ngày thành số thứ tự theo giờ Việt Nam (LibraryDay). Lấy 12 giờ trưa của ngày đó.
    init(libraryDay: Int64) {
        self.init(timeIntervalSince1970: Double(libraryDay) * 86_400 + 5 * 3_600)
    }
}

private extension String {
    /// Số cố định theo nội dung chữ, để một cuốn luôn có cùng màu bìa.
    var stableNumber: Int { unicodeScalars.reduce(7) { ($0 * 31 + Int($1.value)) % 100_003 } }
}
