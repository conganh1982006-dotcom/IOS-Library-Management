# Quy tắc nghiệp vụ

Bảng dưới mô tả quy tắc nghiệp vụ và service SQL tham chiếu. Với iOS, hợp đồng ghi và phạm vi batch cụ thể ở [Transaction_Specification.md](Transaction_Specification.md). Tên dueOn của bản tham chiếu tương ứng dueDay trên Swift/Firestore.

|Sự kiện|Điều kiện|Kết quả trong cùng transaction|
|---|---|---|
|Tạo yêu cầu|Borrower cho bản thân hoặc Staff/Admin thay mặt. Giỏ SwiftUI chỉ giữ bookId → quantity nguyên dương. Không gửi giỏ trống.|PENDING + toàn bộ dòng yêu cầu + actor. Kho giữ nguyên.|
|Duyệt / từ chối / hủy|Staff/Admin xử lý PENDING. Chủ yêu cầu hoặc Staff có thể hủy PENDING/APPROVED. Chỉ trạng thái APPROVED hợp lệ cho bàn giao theo yêu cầu.|Ghi người xử lý và audit. APPROVED chưa giữ chỗ.|
|Checkout|Khóa request nếu có, borrower, từng copy theo thứ tự ổn định, đầu sách và policy. Check borrower/catalog active, copy AVAILABLE và đủ đúng từng đầu sách. Direct checkout bỏ request.|Tạo header + từng item + snapshot, đổi copy sang BORROWED, fulfill request, ghi audit. Xung đột thì rollback toàn bộ, refresh kho và quét lại. Không tự giảm số lượng đã duyệt.|
|Gia hạn|BR-09: Staff/Admin chọn đúng loanItemId ACTIVE với issuedOn ≤ ngày thư viện ≤ dueOn, gửi expectedDue và commandId.|Giữ originalDueDate; ghi hạn cũ/mới vào audit; cộng renewalDays từ snapshot vào dueOn hiện tại, tăng renewals của đúng một item. Nếu áp dụng giới hạn trong tương lai phải duyệt chính sách trước.|
|Trả từng cuốn / trả nhiều|Chọn những item ACTIVE cần trả. Trả nhiều gọi close_item nhiều lần trong cùng session. Lỗi một dòng rollback toàn bộ nhóm đã chọn.|Đóng RETURNED, ghi ngày và người nhận. Cuốn là AVAILABLE khi trả lành, DAMAGED khi ghi issue trong cùng transaction. Phiếu hoàn tất khi không còn item ACTIVE.|
|Mất sách|Đóng item đang mượn với lost=True. Nhân viên nhập số tiền và căn cứ nếu phát sinh phí mất.|LOST, không đưa vào tồn có thể cho mượn. Với phí phát sinh, gọi assess(..., LOST_BOOK, ...) trong cùng session.|
|Báo hỏng hàng loạt|Mỗi mục có Copy ID, lý do và loanItemId tùy chọn. Không báo lên cuốn đang mượn ngoài luồng trả hỏng.|Một batch_id, nhiều report_id, mỗi cuốn chuyển trạng thái một lần. Có thể mở nhiều issue trên cùng cuốn.|
|Sửa chữa|Bắt đầu sửa một issue OPEN. Hoàn tất đúng report_id kèm lý do xử lý. Giữ lịch sử OPEN → REPAIRING → RESOLVED hoặc OPEN → RESOLVED.|Nếu còn issue đang sửa thì UNDER_REPAIR, còn issue mở thì DAMAGED, hết issue mới AVAILABLE. Giải quyết lại trả kết quả đã hoàn tất. LOST/RETIRED giữ nguyên trạng thái.|
|Thanh lý|Chỉ Admin. Không còn active loan. Ghi lý do.|RETIRED là trạng thái cuối. Cho phép đóng hồ sơ sửa của cuốn đã thanh lý mà không hồi kho.|
|Phạt|LateDays = max(0, ngày đóng − hạn). D ngày bậc 1, r1/r2 là đơn giá snapshot.|OVERDUE = min(LateDays,D) × r1 + max(0,LateDays−D) × r2. VND nguyên. Ngày trễ 10 là 10.000, ngày 11 là 12.000. Phát sinh fine khi đóng lượt nếu phí > 0.|
|Thanh toán|Borrower khởi tạo cho bản thân, Staff có thể ghi thay. Cùng paymentId phải cùng fine, actor và tiền. Khóa fine trước khi xác nhận.|PENDING không giảm nợ. SUCCESS giảm đúng một lần. Chặn overpay cả lúc tạo và xác nhận. FAILED không giảm nợ. Nhân viên xác nhận giao dịch mô phỏng. Không có cổng thật.|
|Miễn giảm|Staff/Admin, lý do bắt buộc, 0 < số miễn ≤ dư nợ ngay lúc ghi.|Cộng waivedVnd và append audit cùng commit. Không làm mất số tiền phạt gốc hay lịch sử thu.|
|Thay đổi policy / quyền|Admin được xác thực. Kiểm tra kiểu và giá trị. Cấp role và liên kết UID qua provisioning hoặc Console. Demo dùng tài khoản giả trên emulator.|Policy chỉ chi phối loan phát sinh sau. Ghi actor, trước/sau và server timestamp. Vô hiệu tài khoản thay cho xóa lịch sử.|

**Retry và xác nhận.** Chỉ hiển thị thành công sau commit. Trên Firestore tái dùng ticketId/paymentId của cùng intent. Transaction tự chạy lại khi tài nguyên đã đọc thay đổi. Với các lệnh không tự nhiên idempotent như gia hạn, miễn phí, tạo batch/assessment hay tạo yêu cầu, Swift tạo commandId trước khi gửi, đọc receipt từ server và so identity, action, target cùng dữ liệu intent trước khi trả kết quả cũ. Quy tắc ghi receipt và bằng chứng từng nghiệp vụ ở Transaction_Specification.md. Trong bản SQL, Operations.once bọc thao tác bên trong session, khóa theo actor, ghi receipt cùng commit và phát hiện payload bị đổi. Renew tự gọi wrapper. Với các lệnh khác cần replay, adapter gọi wrapper đúng một lần. Không retry lỗi validation như thiếu tồn kho. MySQL deadlock có thể retry cả transaction với cùng intent.

**Số liệu thống kê.** Tồn khả dụng đếm status AVAILABLE. Dashboard hỏng đếm số cuốn đang cách ly do tình trạng DAMAGED hoặc UNDER_REPAIR, theo thư viện hoặc bookId. Trang lịch sử đọc mọi issue gồm cả cuốn đã thanh lý. Một cuốn có ba issue vẫn góp 1 vào dashboard. Dư nợ là tổng các fine của borrower, mỗi fine bằng original − waived − tổng payment SUCCESS. Chỉ lưu paidVnd như một tổng phụ có thể đối soát trên Firestore.

## Số tiền trên màn hình Borrower

|Trường|Nguồn|Có thể thanh toán?|
|---|---|---|
|outstandingVnd|Tổng dư còn lại của các fine đã lập, kể cả phạt hỏng/mất. Trừ số đã miễn và payment SUCCESS.|Có, chỉ theo fineId và số dư của fine đó.|
|estimatedOverdueVnd|Tổng phí tạm tính của các item ACTIVE quá hạn. Dùng dueOn hiện hành của item và bậc/đơn giá snapshot của chính ticket.|Chưa. Đọc summary không tạo hoặc cập nhật fine.|

Ví dụ: ngày 21/01, item có hạn 15/01 đã trễ sáu ngày. Trước khi trả, summary hiển thị nợ 0 và ước tính 6.000 VND. Yêu cầu renew bị từ chối, kể cả retry. Sau khi trả, nợ là 6.000 và ước tính của item bằng 0. Xác nhận thanh toán 2.000 còn nợ 4.000. Nếu đã gia hạn hợp lệ đúng 15/01, hạn hiện hành thành 22/01. Trả 23/01 trễ một ngày và phạt 1.000 theo snapshot. Cả hai mốc hạn đều truy vết được.

**Sửa hạn ngoài luồng.** Không cung cấp endpoint PATCH dueOn, kể cả cho Admin trong demo. Chỉ renew có precondition mới đổi hạn hiện hành. SQL trigger bảo vệ original_due_date, còn người có quyền DML trực tiếp vẫn có thể sửa due_on ngoài service. Kiểm soát quyền DB và bảo toàn audit là điều kiện vận hành. Nếu có chênh lệch trong bản V2.1 cũ, so issuedOn + policy.loanDays, số lần renew và từng mốc audit trước khi quyết định xử lý. Không tự dựng lại hạn trung gian hay thu bổ sung khi thiếu bằng chứng.
