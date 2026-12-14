# Firestore · mô hình vận hành cho Swift

Dùng 14 collection nghiệp vụ của V2.1.1. Mỗi document liên kết sang collection khác qua String document ID. Dictionary đầy đủ cho 15 kiểu Swift, các field nullable, enum và phép biến đổi thời gian nằm trong [Swift_Model_Mapping.md](Swift_Model_Mapping.md). BookAuthors được biểu diễn bởi books.authorIds. BorrowRequestItem là phần tử logic của giỏ.

|Nhóm document|Nguồn dữ liệu khi chạy|Cách bảo toàn quan hệ|
|---|---|---|
|users, borrowers|Auth UID liên kết profile và hồ sơ thư viện|Provisioning gắn hai chiều. App chỉ sửa preferences của chính mình và các field hồ sơ được cấp.|
|authors, categories, books, copies|Metadata seed giữ các giá trị chưa kiểm chứng ở null. Trạng thái của từng copy quyết định tồn khả dụng.|Count copies theo bookId và status AVAILABLE. books.availableCount là số mở sổ. Khi Admin cấp ISBN/barcode lần đầu, thêm document giữ mã ở isbnClaims hoặc barcodeClaims trong cùng commit.|
|borrowRequests|bookIds là mảng 1–2 slot có thể lặp lại một title|Quyền xử lý gắn với trạng thái; request FULFILLED liên kết đúng ticket, borrower và các title.|
|loanTickets, loanItems|Ticket chụp toàn bộ policy tại checkout. Item có originalDueDay, dueDay và closedDay; đơn vị là ngày lịch địa phương mã hóa Int64.|Mỗi item khớp một slot của ticket và một tài sản. activeLoanItemId trên copy chỉ được gán cùng sự kiện bàn giao.|
|damageReports|Một document mỗi issue, batchId nhóm vụ việc|Counters trên copy và trạng thái report cùng đổi. repairCost là chi phí của thư viện.|
|fines, finePayments|Fine đã ghi sổ, waivedVnd và paidVnd xác định dư nợ. Estimated đọc từ active item và snapshot.|Trả trễ tạo fine xác định theo item, payment SUCCESS dùng đúng fineId, số tiền và confirmer.|
|settings, auditLogs|Policy hiện hành tại settings/default; mỗi hành động có một receipt ID bất biến|Receipt liên kết document nghiệp vụ qua targetId và lastOp, lưu thời gian server. Renew lưu hạn trước/sau; waiver ghi số miễn trước/sau.|

**Chuyển từ V2.1.1.** Seed chỉ gồm authors, books, categories, copies và settings. Không cần chuyển đổi file seed. Khác biệt wire format ảnh hưởng fixture giao dịch tự tạo bằng server SDK cũ. Dùng project emulator sạch cho các test mới. Các chỉ mục cho borrower summary, tìm sách và lịch sử giao dịch nằm ở firebase/firestore.indexes.json. Cấu trúc SQL tham chiếu giữ nguyên trong sql/schema_v2.sql.

**Quyền đọc.** Borrower phải lọc borrowerId của chính họ khi query giao dịch. Borrower đọc được các field trên copy AVAILABLE, kể cả mã kệ, barcode hoặc ID kỹ thuật của thao tác trước nếu có. Nội dung audit của nhân viên và báo cáo hỏng vẫn cần quyền riêng. Tra cứu nhiều tài liệu cho financial summary có thể đến từ hai thời điểm khác nhau. Xem [Swift_Integration_Guide.md](Swift_Integration_Guide.md) và [Transaction_Specification.md](Transaction_Specification.md) để triển khai query và chốt thanh toán.
