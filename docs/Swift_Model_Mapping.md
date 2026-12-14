# Swift model mapping · direct client

Document IDs là String từ documentID hoặc @DocumentID var id: String?. Application ID tạo mới bằng UUID().uuidString.lowercased(). Các reference bên dưới là String ID tương đối với collection chỉ định. VND, số đếm và ngày nghiệp vụ dùng Int64. createdAt, handledAt, reportedAt, resolvedAt, assessedAt và confirmedAt dùng Firestore Timestamp hoặc Date được Codable chuyển đổi. Dùng serverTimestamp trong write dictionary. Trường optional có thể nil khi decode, nhưng với schema exact() khi tạo document phải gửi NSNull() cho key bắt buộc có mặt. Mảng giữ đúng thứ tự. lastOp là ID audit receipt. Không serialize document ID vào payload.

|Model Swift / collection|Các thuộc tính Firestore và kiểu Swift|
|---|---|
|User / users|uid lấy từ document ID; role: Role; active: Bool; displayName: String; borrowerId: String?; preferences?: {language: String, darkMode: Bool}.|
|Borrower / borrowers|uid: String?, displayName: String, active: Bool; phone?, email?, lastOp?: String. Staff tạo hồ sơ không có uid. Địa chỉ email và link UID do provisioning quản lý.|
|Book / books|title, titleKey: String; categoryId: String?; authorIds: [String]; isbn, synopsis, coverUrl, publisher, languageCode, edition: String?; publicationYear,pageCount: Int64?; active: Bool; availableCount: Int64 (giá trị seed lịch sử); lastOp: String?.|
|Author / authors|name: String; birthYear: Int64?; biography, nationality, portraitUrl: String?; active: Bool; lastOp: String?.|
|Category / categories|name: String; active: Bool; lastOp: String?.|
|BookCopy / copies|bookId: String; status: CopyStatus; conditionGrade: Condition?; shelfLocation, barcode, activeLoanItemId, lastIssue, lastOp: String?; openIssues,repairingIssues: Int64. openIssues gồm cả các issue đang sửa.|
|BorrowRequest / borrowRequests|borrowerId,createdBy,lastOp: String; bookIds: [String]; status: RequestStatus; createdAt: Timestamp; handledBy,rejectionReason,ticketId: String?; handledAt: Timestamp?.|
|BorrowRequestItem / giá trị trong cart|bookId: String, quantity: Int. ViewModel nhóm các phần tử bookIds theo bookId. Ví dụ [A,A] → một dòng quantity=2. Submit flatten lại tối đa hai slot.|
|LoanTicket / loanTickets|borrowerId,issuedBy,lastOp: String; requestId: String?; createdAt: Timestamp; issuedDay: Int64; policy: LibrarySettings snapshot đầy đủ của settings/default; copyIds,bookIds: [String], index tương ứng.|
|LoanItem / loanItems|ticketId,copyId,bookId,borrowerId,lastOp: String; slot: Int; state: LoanState; originalDueDay,dueDay,renewals: Int64; closedDay: Int64?; closedBy,closeMode: String?. ID = ticket ID + “_0” hoặc “_1”.|
|DamageReport / damageReports|copyId,batchId,reason,reportedBy,lastOp: String; loanItemId,damageType,severity,resolvedBy,resolution: String?; repairCost: Int64?; state: IssueState; reportedAt: Timestamp; resolvedAt: Timestamp?.|
|Fine / fines|borrowerId,loanItemId,reason,lastOp: String; damageReportId,lastPayment: String?; kind: FineKind; originalVnd,paidVnd,waivedVnd: Int64; assessedAt: Timestamp.|
|FinePayment / finePayments|fineId,borrowerId,initiatedBy,lastOp: String; amountVnd: Int64; state: PaymentState; mode: SIMULATED; confirmedBy: String?; createdAt: Timestamp; confirmedAt: Timestamp?.|
|LibrarySettings / settings/default|loanDays, renewalDays, tierDays, rateFirst, rateNext: Int64; updatedBy,lastOp: String?. Copy cả map vào loan ticket, kể cả lastOp nếu policy đã cập nhật.|
|AuditLog / auditLogs|action,actorUid,targetId: String; createdAt: Timestamp; note: String?; beforeDue,afterDue: Int64? (bắt buộc key); riêng WAIVE bắt buộc thêm beforeWaived,afterWaived: Int64; POLICY có beforePolicy,afterPolicy: LibrarySettings. ID = commandId.|
|ISBN/barcode registry / isbnClaims, barcodeClaims|Document ID = mã chuẩn hóa, ownerId: String trỏ book hoặc copy. Chỉ Admin get hoặc tạo theo cặp với tài sản.|

Mã document nghiệp vụ dùng 1–128 ký tự ASCII chữ, số, dấu gạch ngang hoặc gạch dưới. commandId dùng tối đa 64 ký tự. Với sách ghi từ iOS, titleKey là title.lowercased(), giữ nguyên dấu tiếng Việt. Các tên trong seed có cùng kết quả khi dùng casefold của migration. Barcode là chuỗi 1–64 ký tự theo tập ký tự của ID. ISBN dùng 13 chữ số hoặc 9 chữ số cộng một chữ số/X. Rules kiểm định dạng và tính duy nhất theo mã lưu. Việc đối chiếu ISBN, checksum và ấn bản vật lý thuộc bước kiểm kê.

## Ví dụ giải mã trong Swift

```swift
import FirebaseFirestore

enum LoanState: String, Codable {
    case active = "ACTIVE", returned = "RETURNED", lost = "LOST"
}

struct LoanItem: Codable {
    @DocumentID var id: String?
    let ticketId, copyId, bookId, borrowerId, lastOp: String
    let slot: Int
    let originalDueDay, dueDay, renewals: Int64
    let state: LoanState
    let closedDay: Int64?
    let closedBy, closeMode: String?
}

func decodeItem(_ snapshot: DocumentSnapshot) throws -> LoanItem {
    try snapshot.data(as: LoanItem.self)
}
```

Read model trên dùng tên field trùng document. Khi đặt tên Swift khác, khai báo CodingKeys, gồm cả id để @DocumentID được giải mã. Tra ticket bằng db.collection("loanTickets").document(item.ticketId) và copy bằng db.collection("copies").document(item.copyId). DTO ghi có key null tường minh cho closedDay, closedBy và closeMode khi mới mượn.

## Enum lưu rawValue

- Role: BORROWER, STAFF, ADMIN. CopyStatus: AVAILABLE, BORROWED, DAMAGED, UNDER_REPAIR, LOST, RETIRED. Condition: NEW, GOOD, FAIR, POOR.
- RequestStatus: PENDING, APPROVED, REJECTED, CANCELLED, FULFILLED. LoanState: ACTIVE, RETURNED, LOST. closeMode: RETURN, RETURN_DAMAGED, LOST.
- IssueState: OPEN, REPAIRING, RESOLVED. FineKind: OVERDUE, DAMAGE, LOST_BOOK. PaymentState cho runtime: PENDING, SUCCESS. V2.1.1 có FAILED để lưu dữ liệu tham chiếu. Thử ghi lỗi bị từ chối và payment giữ PENDING, chưa có kênh tiền thật.
- Audit action: SUBMIT, APPROVE, REJECT, CANCEL, CHECKOUT, RENEW, RETURN, RETURN_DAMAGED, LOST, DAMAGE, START_REPAIR, RESOLVE, ASSESS, WAIVE, PAY_START, CONFIRM, COPY, RETIRE, BOOK, AUTHOR, CATEGORY, BORROWER, POLICY.

## Lịch nghiệp vụ và bản ghi cũ

Ngày dùng số ngày từ epoch ở UTC+7: floor((unixMillis + 25_200_000)/86_400_000). Swift hiển thị ngày local bằng formatter; Rules tính ngày từ request.time. Dữ liệu đang mượn có thể không có closedDay. Giao diện gọi originalDueDay là “hạn ban đầu”. dueDay là hạn hiện hành. SQL vẫn dùng DATE. Luồng giao dịch V2.1.1 dùng dueOn/originalDueDate dạng chuỗi và request.items dạng map; các kiểu đó chỉ dành cho tham chiếu cũ. 94 document seed không có giao dịch thuộc định dạng cũ. Nếu đã tạo fixture riêng bằng SDK quản trị V2.1.1, giữ bản sao và dùng project demo sạch cho bài test mới. Không giả định fixture lịch sử có thể sửa trực tiếp bằng contract mới.

[Firebase Swift Codable](https://firebase.google.com/docs/firestore/solutions/swift-codable-data-mapping)
