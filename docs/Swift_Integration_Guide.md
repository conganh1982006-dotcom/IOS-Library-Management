# SwiftUI · MVVM + Service Layer

Trong Xcode thêm package firebase-ios-sdk, chọn FirebaseAuth, FirebaseFirestore và FirebaseCore. Bind Firestore/Auth instance cùng một FirebaseApp. View chỉ đưa intent cho ViewModel. Service nhận UID từ phiên Auth, chuẩn hóa payload, thực hiện command, đợi commit và trả kết quả cho ViewModel. Hai ví dụ có code trong swift/DirectLoanService.swift: checkout hai cuốn và renew có replay. File ở dạng tham chiếu, chưa biên dịch với Xcode trong lần bàn giao.

## API contracts

|Service và entry points đề nghị|Nguồn đọc/ghi|Kết quả gọi và tình huống cần xử lý|
|---|---|---|
|AuthService.signIn(email,password), switchDemo, signOut|Firebase Auth; get users/{current.uid} từ server|Trả active role và borrowerId đã cấp. Khi đổi account, hủy listener, await signOut/signIn, làm sạch data ViewModel và đăng ký query mới. Không truyền role vào update profile.|
|BookService.search(prefix,filters,cursor), detail(bookId)|books active, categoryId hoặc authorIds; order titleKey; get authors/categories|Chuẩn hóa tìm kiếm nhất quán với titleKey, phân trang. Hiển thị trường metadata optional khi có. Đọc availability bằng count như bên dưới.|
|InventoryService.availableCount(book), damagedByTitle(), copies(book,status)|copies where bookId + status; damageReports where copyId|Borrower chỉ query AVAILABLE. Staff nhóm copy DAMAGED/UNDER_REPAIR theo bookId và drill-down issue. Một copy có nhiều issue vẫn tính một.|
|BorrowRequestService.submit(cart,borrower,id), decide, cancel|request + receipt; submit lấy title IDs từ ViewModel|Trả requestId/status. Stock không đổi sau submit/approve. Staff có thể submit thay một borrower active.|
|LoanService.checkout, returnItem, returnCleanPair, renew, markLost|Xem 3–6 và 9 trong Transaction_Specification.md|Trả ticketId/loanItemId/hạn mới. Copy quét trùng, state đã đổi, stale intent, role sai hoặc quá hạn đều có thể bị từ chối tại commit.|
|DamageService.reportBatch, startRepair, resolveIssue|issue + copy + receipt; mỗi issue một ID, batchId dùng chung|Trả danh sách issue ID; commit cả batch mới refresh dashboard. Close damaged loan dùng contract RETURN_DAMAGED trong LoanService.|
|FineService.summary, assessDamage, assessLost, waive|fines của borrower, ACTIVE loanItems và snapshot tickets; ASSESS/WAIVE|Trả outstandingVnd và estimatedOverdueVnd riêng. Overdue khi close dùng FineCalculator, Rules tính lại.|
|PaymentService.initiate(fineId,amount,intentId), confirm(paymentId,op)|finePayments, fines + receipt|Intent PENDING có chủ; CONFIRM đọc lại balance và state để cộng chính xác. Mọi payment đều SIMULATED.|
|AdminService.saveBook/saveCopy/saveAuthor/saveCategory, retire, updatePolicy; Staff borrower profile methods|Catalog, policy, ISBN/barcode claim và audit|Đọc phiên hiện hành; giữ nguyên seed availableCount. Claim field thay đổi từ null sang mã mới trong cùng batch tạo registry khi cần. User/role provisioning theo Demo_Account_Setup.md.|

## Utilities và cách ghi

- **DateHelper** chuyển ngay từ Date sang library-day integer. Hiển thị bằng calendar Asia/Ho_Chi_Minh, định dạng riêng theo locale. Giá trị ngày của client chỉ là đề nghị; request.time quyết định.
- **FineCalculator** dùng Int64: n=max(0,today−dueDay), phí=min(n,tierDays)×rateFirst + max(0,n−tierDays)×rateNext. Đọc tier và cả hai rate từ đúng ticket. Xem summary không tạo record.
- **Validators** xác minh cart có 1–2 slot, số lượng dương, mỗi scan có copyId riêng, owner có thể chọn, tiền nguyên VND, ISO/ISBN đã chuẩn hóa trước claim, reason có nội dung và đủ/đúng optional keys. Kiểm tra ở client để hiển thị lỗi sớm; Rules là kiểm tra bắt buộc.
- **IDGenerator** sinh UUID ổn định cho một lần bấm. Giữ commandId + actor + payload trong ViewModel hoặc local pending-intent storage đến khi biết kết quả; không tái sinh ID trong closure giao dịch.
- **Codable** dùng cho read models. Mutation DTO gửi chính xác các key của contract. Swift nil có thể làm Codable bỏ key. Với create bắt buộc nullable, dùng NSNull() hoặc explicit-null wrapper đã kiểm thử. Dùng FieldValue.serverTimestamp() cho mốc phát sinh. Tránh full replace khi chỉ cần updateData trên loan/copy.

## Những luồng cần triển khai đúng

**Checkout.** Có thể đọc trước policy và copy để dựng màn hình. Atomic writeBatch gửi ticket + các item + các copy + receipt + fulfillment nếu có request. Rules kiểm lại stock và policy. Có hai cuốn cùng đầu thì bookIds lặp, copyIds khác nhau. Sau lỗi đường truyền, dùng cùng op, đọc receipt riêng của actor từ server và so đối tượng, slot, borrower, request với ticket đã commit. Nếu không khớp, trả conflict.

**Renew.** Swift runTransaction đọc receipt trước. Nếu có matching actor/action/target/beforeDue, trả afterDue cũ. Nếu chưa có, đọc item và policy snapshot của ticket; so expectedDue với hạn đang hiển thị. Chỉ sau khi tất cả read xong mới ghi receipt và update dueDay + renewals + lastOp. Không thực hiện UI side effect trong transaction callback có thể được Firebase chạy lại. Khi hai phiên gửi cùng commandId, Rules có thể từ chối commit thứ hai trước khi SDK retry. Sau lỗi, đọc receipt từ server và chỉ trả thành công khi actor/action/target/beforeDue khớp. Nếu thiếu receipt, giữ lỗi gốc. Nếu mất kết nối, giữ intent pending để đối soát khi online.

**Replay sau mất kết nối.** Với mọi intent đang chờ, giữ cả payload gốc và UID. Nếu đã có receipt, đối chiếu actor/action/target trước, rồi so payload có chứng cứ bất biến (slot trên ticket, số tiền/người tạo trên payment, hạn trên receipt renew, số miễn hoặc policy trước/sau). Với thao tác sửa danh mục, receipt chỉ ghi đích và người sửa. Nếu thiết bị mất cả payload gốc và tài liệu đã được sửa tiếp, hiển thị lịch sử cùng trạng thái hiện tại và yêu cầu người vận hành đối soát. Không suy ra một giá trị cũ đã được chấp nhận hoặc gửi lại với ID mới.

**Summary của Borrower.** Lấy toàn bộ fines where borrowerId==self rồi cộng từng dư nợ. Query loanItems where borrowerId==self and state==ACTIVE order by dueDay. Gom ticketId trùng và tải mỗi snapshot policy một lần để tính estimate. Dùng queries có bộ lọc owner thực tế: với drill-down thêm cả borrowerId và ticketId/fineId. Khi một item vừa đóng, hai listener có thể cập nhật lệch nhịp; giữ hai cột riêng và refresh sau commit. Chỉ fine document đã lập mới là nguồn cho payment. Ví dụ trễ 6 ngày theo policy seed: trước trả 0 nợ / 6.000 ước tính; sau trả 6.000 nợ / 0 ước tính.

**Availability.** Swift Firestore aggregation tương đương query copies.whereField("bookId",isEqualTo:id).whereField("status",isEqualTo:"AVAILABLE").count.getAggregation(source:.server). Có thể cache kết quả để hiển thị nhưng phải coi stock có thể thay đổi trước bàn giao. Query count của Borrower phải kèm status đúng cho Rules.

**Lỗi và chuyển phiên.** Với permissionDenied, refresh role, ngày và trạng thái resource trước khi hiện thông báo phù hợp. Không retry vô hạn. Với aborted/unavailable, dùng cơ chế retry SDK và cùng commandId. Không xem local snapshot có pending writes là đã bàn giao/thu tiền. Login demo trên thiết bị dùng chung nên dùng MemoryCacheSettings cho Firestore trong cấu hình demo. Chặn hiển thị dữ liệu tài chính cache phiên trước và tháo listeners lúc logout.

**Kiểm iOS trên máy nhóm.** Thêm Swift file vào target, build bằng Xcode với package đã resolve. Chạy sign-in lần lượt ba account, checkout 2 cuốn, thử quét cùng copy từ thiết bị thứ hai, trả một cuốn trễ và xác nhận payment bằng identity khác. Kiểm tra lỗi ở Firebase Emulator Requests và trạng thái sau commit. Không coi build hoặc Emulator là đã PASS từ kết quả syntax của JS.

[Firebase Apple SDK / Codable](https://firebase.google.com/docs/firestore/solutions/swift-codable-data-mapping) · [Firebase transactions](https://firebase.google.com/docs/firestore/manage-data/transactions) · [Password auth on Apple platforms](https://firebase.google.com/docs/auth/ios/password-auth)
