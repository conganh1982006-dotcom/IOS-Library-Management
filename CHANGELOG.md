# Task 02 · Direct Swift–Firebase (11/12/2026)

- Duyệt A. SwiftUI/MVVM gọi Firebase Auth và Firestore qua Swift SDK. Python/MySQL giữ vai trò migration và kiểm thử tham chiếu.
- Thay Rules đọc là chính bằng điều kiện cho từng mutation. Các quyền về tài khoản gắn với UID do quản trị cấp. App ADMIN quản lý danh mục, policy và thanh lý; chỉ nhân viên khác người tạo có thể xác nhận thanh toán mô phỏng.
- Thêm receipt bất biến; bảo vệ checkout, trả, xử lý hỏng/mất, phạt, payment, waiver và lịch sử policy bằng kiểm tra sau commit. Các ngày vận hành dùng Int64 library day UTC+7 và thời gian server. Index hạn trả chuyển sang dueDay; bổ sung index audit theo target.
- Request ghi bookIds có thứ tự. Request/checkout nguyên tử hỗ trợ một hoặc hai cuốn. Trả lành hai cuốn và báo hỏng trên hai tài sản có batch riêng. Khi phải chia lô, mỗi kết quả phải được hiển thị riêng. Không đổi hạn mức mượn của borrower hay số lần renew.
- Số lượng khả dụng lấy từ copy AVAILABLE. Giữ nguyên giá trị mở sổ availableCount. ISBN/barcode được giữ bằng registry tạo đúng một lần. Hai registry là collection kỹ thuật, ngoài 14 collection nghiệp vụ.
- Bổ sung model mapping, hợp đồng 16 nghiệp vụ, hướng dẫn Swift, mẫu checkout/renew, hai suite Firebase dùng client SDK và provisioning Auth/Firestore Emulator. Tách test server SDK V2.1.1 sang opt-in, project demo riêng.
- Giữ nguyên file SQL, script migration, seeder, validator, seed 94 document và dữ liệu ấn bản tham khảo. Trang Test_Report ghi riêng kết quả offline, Emulator và phần iOS chờ xác minh.

# V2.1 → V2.1.1 · Task 01.1

|Thành phần|Thay đổi có ảnh hưởng đến người dùng / lập trình viên|
|---|---|
|Gia hạn|Chặn khi today > dueOn hoặc item đã đóng. Cho phép gia hạn đúng hạn. SQL reference đổi chữ ký renew thành (itemId, expectedDue, commandId). Mọi caller kể cả test cũ đã cập nhật. Replay trả hạn đã commit; hai ý định đồng thời dựa trên cùng hạn chỉ một lệnh có thể gia hạn.|
|Lịch sử và công nợ|Thêm originalDueDate, audit trước/sau, helper công thức chung và hai giá trị financial summary. OVERDUE được tạo trong lúc đóng item và có uniqueness theo loan item. Bỏ khả năng lập OVERDUE tùy ý bằng assess. DAMAGE và LOST_BOOK còn dùng assess như trước.|
|Bổ sung ERD|Thêm 12 trường trong sáu entity, gồm barcode optional unique. report_batch vẫn nhận tuple cũ và cho phép kèm dictionary damageType/severity. repair nhận thêm repair_cost tùy chọn. decide nhận thêm rejection_reason và ghi handled_at.|
|Firestore|Checkout thêm originalDueDate. Thêm renew tham chiếu với transaction + receipt và hợp đồng summary. Bổ sung test client bị chặn sửa hạn. Không có API/SwiftUI mới và không đổi rule cấp quyền.|
|Seed / import|Version manifest 2.1.1, 94 document. Thêm NULL tường minh, đổi hash seed. Thêm script upgrade dành cho bản SQL V2.1 có dữ liệu, tách khỏi fresh install.|
|Metadata|Thêm docs/Metadata_Reference.json làm tài liệu kiểm kê cho năm tựa; tách hẳn khỏi public seed.|
|Tài liệu / test|Thêm Review_Response, ADR, changelog, native smoke test. Cập nhật README, Business Rules, logical design, field dictionary, relationship spec, Firestore model, migration/test reports, SQL validation và Python/JS tests. Legacy audit và dữ liệu mapping vẫn giữ nguyên.|
