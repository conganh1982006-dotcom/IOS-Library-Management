# Task 01.1 · Phản hồi Independent Review

Bản sửa 2.1.1 tiếp tục từ ZIP 28 file của V2.1. Mục tiêu chặn mất tiền phạt khi gia hạn, khớp các thuộc tính ERD và xác định điều kiện để tích hợp Firebase. Đây là biên bản lịch sử của Task 01.1. Chủ dự án đã duyệt phương án A ở Task 02; quyết định và hợp đồng hiện hành nằm trong Architecture_Decision_Record.md và Transaction_Specification.md.

|Mục review|Thay đổi / cách xác minh|Kết quả|
|---|---|---|
|P0 · BR-09|Trên V2.1 đã tái hiện ca 01/01 → hạn 15/01 → renew 21/01 → hạn 22/01 → trả cùng ngày, 0 fine. Ở 2.1.1, cùng dữ liệu từ chối cả hai lần gửi, hạn giữ 15/01, renewals bằng 0, trả ngày 21/01 tạo đúng một fine 6.000 VND.|PASS tại service SQL trên SQLite. Có test native và emulator để chạy lại.|
|P0 · kiến trúc|ADR so sánh A/B theo chín tiêu chí. Đề xuất B do các thao tác mượn nhiều cuốn, thu tiền, quản trị tài khoản cần xác thực xuyên document. Đổi lại, nhóm phải bảo đảm các thiết bị kết nối được với máy chạy API.|Đề xuất tại V2.1.1; Task 02 đã duyệt A.|
|P1 · ERD|Thêm đủ 12 thuộc tính vào SQL/dictionary và hợp đồng document Firestore. Dữ liệu chưa biết giữ NULL. Hai khóa kỹ thuật cho barcode và chống lặp OVERDUE không tạo entity mới.|16 entity, 14 business collection.|
|P1 · tài chính|Summary đọc hai giá trị riêng trong một snapshot SQL. Estimate tính theo ngày của thư viện và chính sách từng loan. Return/lost đóng item và ghi fine trong một transaction. Trả hỏng có thể có thêm khoản DAMAGE độc lập.|Test ranh giới ngày 0/1/10/11, waiver, partial payment, quyền đọc và chuyển estimate sang posted.|
|Metadata|Tạo năm bản ghi tham khảo cùng bốn tiểu sử trong Metadata_Reference.json. Bốn ấn bản sách có ISBN, số trang và tham chiếu bìa. Bản còn lại là bài báo trong Mind, có DOI và trang 433–460. Tựa Einstein trong SQL quá chung để định danh chắc chắn cả tác phẩm.|0 ấn bản vật lý được xác minh. Không gắn dữ liệu tham khảo vào 80 cuốn.|
|Kiểm chứng|Chạy suite Python, dry-run, kiểm lại migration từ SQL V1. Kiểm tra công cụ MySQL/Emulator, thử chạy JS Rules suite. Môi trường thiếu server, CLI và SDK tương ứng.|Chi tiết PASS / SKIPPED / NOT TESTED nằm trong Test_Report.md.|

## Thuộc tính ERD được đối chiếu

|Entity|Trường Firestore → SQL|Quy tắc|
|---|---|---|
|Books|publicationYear → publication_year; edition → edition|Năm xuất bản và nhãn của đúng ấn bản. Tựa sách đơn thuần chưa đủ căn cứ.|
|Authors|nationality → nationality; portraitUrl → portrait_url|Optional. Tiểu sử tác giả chỉ dùng làm tham khảo riêng trong lần bàn giao này.|
|BookCopies|shelfLocation → shelf_location; barcode → barcode|Optional. Barcode dạng text, unique khi có, giữ số 0 đầu.|
|DamageReports|damageType → damage_type; severity → severity; repairCost → repair_cost|Optional. Chi phí sửa nonnegative integer VND, 0 khác NULL. Không tự phát sinh phạt người mượn.|
|BorrowRequests|rejectionReason → rejection_reason; handledAt → handled_at|Lý do tùy chọn cho REJECTED. Timestamp do hệ thống ghi khi Staff duyệt/từ chối.|
|LoanItems|originalDueDate → original_due_date|Bắt buộc cho loan mới. dueOn/due_on là hạn hiện hành. Lưu diễn biến trong audit. Không thêm giới hạn lần gia hạn.|

## Bản ghi demo và bước xác minh

Metadata_Reference.json dùng khóa references/authorReferences và không chứa document Firebase. Mỗi dòng có source, editionOrIssue, ISBN (nếu có), năm, trang, ngôn ngữ của chính tài liệu tham khảo, synopsis, coverReferenceUrl và ghi chú bằng chứng. Với Turing, xem DOI và platform xuất bản ở trường evidenceNote; không có ISBN/bìa sách để gán. Nếu kiểm kê thật, so ảnh trang tên, trang bản quyền và barcode của từng cuốn với ISBN/ấn bản trong tài liệu tham khảo trước khi cập nhật catalog. Nếu một đầu sách có nhiều ấn bản, phân loại lại đúng cuốn trước khi gán thuộc tính dùng chung.

Cập nhật Task 02: chủ dự án đã duyệt A và đã có kết quả Emulator với client SDK trong Test_Report.md. Chưa xác minh Xcode, hai thiết bị iOS hoặc MySQL 8 native.
