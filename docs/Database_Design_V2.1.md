# Logical database V2.1 · correction 2.1.1

Ứng dụng iOS dùng Firebase Auth và Firestore. MySQL 8.0.16+ là mô hình quan hệ đối chiếu. Hai kho không đồng bộ hai chiều. Giữ 16 entity đã duyệt. Các trường bổ sung phục vụ ràng buộc hoặc truy vấn sẵn có.

|Nhóm|Quyết định và lý do|
|---|---|
|Users / Borrowers|UID phân biệt chữ hoa và thường. Một hồ sơ nghiệp vụ có thể tồn tại trước tài khoản. Người có quyền provisioning liên kết hồ sơ sau khi xác minh danh tính. Unique nullable UID tránh hai hồ sơ dùng một tài khoản. Tạo/chuyển vai trò do người quản trị Firebase thực hiện ngoài app.|
|Catalog|Books là đầu sách/ấn bản. ISBN, số trang, bìa, tóm tắt, nhà xuất bản, ngôn ngữ và tiểu sử tác giả có thể để trống. Một sách có thể chưa phân loại hoặc chưa biết tác giả. BookAuthors dùng PK ghép.|
|Inventory|BookCopies là tài sản. ID ổn định, mỗi cuốn chỉ có một trạng thái tại một thời điểm. Condition mô tả chất lượng, NULL thể hiện chưa kiểm kê. Các nhãn ordinal trong seed chỉ phục vụ kiểm kê ban đầu. ID mới tạo bằng UUID/auto-ID và kiểm tra uniqueness.|
|Requests / Loans|Một yêu cầu chứa từng đầu sách và số lượng. Một phiếu chứa từng cuốn đã bàn giao. Nullable unique request_id hỗ trợ mượn trực tiếp và giới hạn mỗi request tối đa một phiếu. FK ghép giữ cùng borrower ở cả hai.|
|Từng loan item|Hạn, số lần gia hạn, tình trạng và người đóng nằm ở từng dòng. Active-copy generated column + UNIQUE giữ lịch sử nhiều lần nhưng cấm hai lượt đang mở. LOST là đã đóng vì báo mất. returned_on ghi ngày đóng trong trường hợp này.|
|Damage|Một issue thuộc đúng một cuốn. batch_id nhóm báo cáo nhiều cuốn, không thêm bảng header khi không có thuộc tính riêng của batch. FK ghép buộc issue có kèm loan phải khớp Copy ID. Giữ nguyên cả issue đã giải quyết.|
|Finance|Mỗi fine thuộc một loan item, có thể tham chiếu issue của chính item. Mỗi payment thuộc một fine. ID payment chính là idempotency key. Tiền VND dùng BIGINT. Một lần trả tiền cho nhiều fines sẽ cần phân bổ, chưa phải yêu cầu.|
|Policy / audit|LibrarySettings giữ chính sách hiện hành. LoanTickets chụp năm tham số tại checkout. AuditLogs dùng append-only trong service và timestamp thật. detail có thể giữ lý do, giá trị trước/sau, request ID nghiệp vụ.|
|Denormalization có chủ đích|SQL tính tồn kho và số dư bằng view. Snapshot chính sách lưu theo sự kiện lịch sử. Firestore lưu borrowerId cùng giao dịch và cộng paidVnd khi xác nhận payment. Swift đếm tồn kho từ các copy AVAILABLE theo đầu sách.|

**Ranh giới thực thi.** DDL kiểm tra PK/FK, enum, số tiền, nullability, tuổi thọ loan, link chéo, uniqueness. Một CHECK của MySQL không kiểm tra được toàn bộ nhiều hàng. Service phải đảm bảo header có detail, trình tự trạng thái, phân quyền, tổng trả không vượt nợ, audit cùng commit. Chỉ cho tài khoản dịch vụ ghi các bảng giao dịch. Cấu hình DDL và migration tách khỏi quyền ứng dụng. Từ chối DELETE trên lịch sử và UPDATE/DELETE trên audit cho tài khoản nghiệp vụ.

**Điểm còn chờ quyết định.** Chưa chốt giới hạn số sách, số lần gia hạn hay số nợ. Không thêm giá trị mặc định cho các giới hạn đó. Mức phí DAMAGE / LOST_BOOK do nhân viên nhập cùng lý do vì chưa có bảng giá duyệt. Hạn tính theo ngày lịch Asia/Ho_Chi_Minh, đúng ngày hạn phạt bằng 0. Đây là quy ước triển khai cần xác nhận. Tạm chọn bàn giao đủ số lượng đã duyệt trong một lần. Có thể thay Copy ID bằng cuốn khác cùng đầu sách. Chỉ hỗ trợ thanh toán mô phỏng.

## Đối chiếu ERD

12 thuộc tính nghiệp vụ được bổ sung vào sáu entity, xem bảng đối chiếu SQL ↔ Firestore trong Review_Response.md. Giữ nguyên 16 entity, PK, FK và cardinality. Barcode là candidate key khi có giá trị. original_due_date bắt buộc với loan mới, không thay đổi khi renew; due_on là hạn hiện hành. Audit lưu các bước gia hạn hợp lệ. Để ngăn tính hai lần, khóa generated UNIQUE overdue_item bảo vệ một OVERDUE fine cho mỗi loan item. Có thể có nhiều fine DAMAGE độc lập. Borrower summary là projection theo ngày đọc, không thêm entity hay collection. Tài liệu ERD đồ họa riêng không có trong bản bàn giao; đối chiếu dùng 12 trường chủ dự án liệt kê và dictionary/schema đã duyệt.
