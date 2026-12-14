# Audit V1 · Java Swing / MySQL

Nguồn triển khai là ZIP người dùng gửi. Báo cáo Group 3 (68 trang) mô tả mục tiêu, sơ đồ, SQL minh họa và các thao tác GUI. Khi hai nguồn khác nhau, migration đọc dump trong ZIP. Không chạy phần reset database của V1. Phạm vi rà soát gồm README, POM, bảy model, cả năm DAO, Main/LoginPage/MainDashBoard, BorrowPopup, ReturnPopup, DatabaseConnection, FineService và SystemClock. Các tên phương thức bên dưới tra được trực tiếp trong ZIP.

## Bốn hành vi tái hiện được

Chạy `tests/test_legacy_predicates.py` trên fixture SQLite biệt lập. Test dùng điều kiện chọn dòng của V1 và phép tính ngày tương đương. Đây là bằng chứng ở mức SQL. Chưa chạy Java GUI hay V1 trên MySQL.

|Điểm kiểm tra|Điều kiện và kết quả quan sát|Nguồn V1|
|---|---|---|
|Mã đầu sách trùng|AST0001 và AST0003 cùng tồn tại. COUNT bằng 2 nên lần thêm chọn lại AST0003. UNIQUE từ chối ghi.|BookDAO.generateBookCode, dòng 258–284|
|Gia hạn nhầm phạm vi|Hai lượt cùng borrower + book. Gia hạn một lần thay đổi cả hai ngày đến hạn.|TransactionDAO.renewBook, ReturnPopup gọi với 7 ngày|
|Sửa xong hai lần|Một issue, available ban đầu 1/3. Hai lượt xác nhận đưa available lên 3/3 thay vì 2/3. CHECK vẫn hợp lệ.|DamagedBookDAO.markAsRepaired, UPDATE issue thiếu điều kiện trạng thái, UPDATE kho dùng bookId truyền riêng|
|Phạt không được lưu khi trả|Trả trễ ngày 01/02 với hạn 08/01. Ngày trả được ghi nhưng total_fee vẫn là 0. FineService tính được số hiển thị. Không có sổ thanh toán.|TransactionDAO.returnBook, getActiveTransactionsForTable, ReturnPopup, FineService|

## Kết luận từ đọc mã

|Quan sát|Hệ quả / đối chiếu báo cáo|
|---|---|
|ReturnPopup nhận borrower_id và book_id. returnBook và returnDamagedBook dùng LIMIT 1, thiếu tns_id và ORDER BY.|Nếu cùng người mượn hai cuốn cùng đầu sách, dòng được chọn trên màn hình không xác định duy nhất dòng cập nhật. Chưa tái hiện nhấn GUI.|
|borrowBook dùng transaction thật, rollback khi SQL lỗi rồi ghi ra console. Hàm trả void. BorrowPopup dòng 162–165 luôn hiện thông báo thành công sau lời gọi.|Có thể hiển thị phiếu đã tạo dù database rollback. Báo cáo mục 3.3/4.3 mô tả atomicity, song atomicity và phản hồi UI là hai việc khác nhau.|
|Kiểm tra available trong BorrowPopup dùng snapshot UI. UPDATE trong borrowBook không có điều kiện available > 0. reportDamage cũng đọc rồi cập nhật, không khóa dòng khi đọc.|CHECK chặn số âm trên engine hỗ trợ. Một người có thể gặp rollback sau khi UI vẫn thấy còn sách. Chưa đo race trên InnoDB.|
|DamagedBookDAO dùng book_id cho mỗi issue, deleteRepairedIssues xóa toàn bộ dòng REPAIRED. Không có Copy ID hay liên kết lần mượn.|Không thể xác định hai issue thuộc một hay hai cuốn, tìm người xử lý, hoặc dựng lại lịch sử đã xóa.|
|BookDAO.deleteBook và BorrowerDAO.deleteBorrower chỉ đếm BORROWED. FK của transactions và damaged_books vẫn tham chiếu dòng lịch sử.|Một dòng đã trả có thể qua precheck nhưng lệnh DELETE bị FK chặn. FK bảo vệ lịch sử. Không kết luận có orphan trong dump hiện tại. Authors/Categories có ON DELETE SET NULL.|
|users.password chứa giá trị dùng đăng nhập, LoginPage so sánh trực tiếp bằng SQL có tham số. DatabaseConnection cấu hình tài khoản DB trong mã. Model User giữ trường password.|PreparedStatement tách tham số khỏi SQL nhưng không bảo vệ mật khẩu lưu trữ. V2 cấp UID mới qua Auth. Không giữ giá trị bí mật của V1.|
|BorrowerDAO sinh code từ tên và đuôi số điện thoại. BookDAO ghép chữ đầu và năm sinh để nhận diện tác giả.|Có thể trùng code giữa hai người. Hai tác giả khác nhau có thể bị gộp trong getOrCreateAuthorId. Đây là suy luận từ thuật toán.|
|UI gọi bộ lọc điện thoại 7–8 chữ số, email giới hạn Gmail. addBorrower ghi qua DAO không tự gọi hai validator này. Một số thuộc tính nullable trong dump.|Đây là ràng buộc của giao diện cũ, chưa được duyệt làm chính sách iOS. V2 cho phép hồ sơ chưa có email/điện thoại.|
|SystemClock giữ LocalDate dùng chung theo phiên. TransactionDAO ghi ngày mượn, hạn và ngày trả từ nguồn này. Loan không lưu nhân viên. Enum có OVERDUE trong khi các truy vấn thao tác chỉ lấy BORROWED.|Một đồng hồ demo có thể thay đổi ngày nghiệp vụ. Dòng vật lý mang trạng thái OVERDUE có thể bị bỏ qua. V2 suy ra quá hạn từ ngày đến hạn.|
|Quantity ở mức đầu sách, model Book có một author_id. AuthorDAO.addAuthor chỉ ghi name. Không có cấp vai trò Borrower, workload giao dịch được gom tại máy Java.|V2 cần mã cuốn, liên kết nhiều tác giả, Auth UID, chủ sở hữu và kiểm tra quyền cho từng thao tác.|

## Khác biệt trực tiếp giữa tài liệu và ZIP

- Trang 20 ghi một Category cho mỗi Book. Dump cho phép category_id và author_id NULL. V2 giữ khả năng thiếu metadata.
- Trang 21 ghi rõ quan hệ Users–Transactions mang tính khái niệm. Dump cũng chủ động bỏ user_id. Có căn cứ cho việc bổ sung issued_by/closed_by.
- Trang 28 minh họa damage_type bắt buộc, VARCHAR(100). ZIP dùng VARCHAR(50) nullable. Trang 33 minh họa một phiếu có khoảng hạn 7 ngày. Dump không có INSERT vào transactions, còn code mượn cộng 14 ngày.
- Trang 50–51 mô tả công thức phạt lũy tiến. FineService thực hiện đúng công thức. Các trang 62–65 mô tả trả hỏng theo transaction. returnDamagedBook thực sự gom ghi trạng thái và issue, song không có bản ghi công nợ hoặc liên kết cuốn vật lý.
- README giới thiệu tìm kiếm, lọc, demo clock, phân quyền giao diện. POM đặt compiler 25, cao hơn mức Java 17+ gợi ý trong README. Kết quả test của báo cáo cũ không được tính vào kết quả V2.1.
