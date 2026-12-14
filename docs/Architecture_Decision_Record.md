# ADR 02 · Approved Option A, 11/12/2026

**Chủ dự án duyệt Native SwiftUI + Firebase Authentication + Cloud Firestore trên Spark.** App dùng Firebase Apple SDK, MVVM và Service Layer. Người dùng đăng nhập bằng một Firebase Auth identity. Client thực hiện read, transaction hoặc atomic write batch theo role trong users/{uid}. Firestore Security Rules là nơi quyết định commit có hợp lệ. UI chỉ thông báo hoàn tất khi SDK nhận xác nhận từ máy chủ.

|Quyết định|Hệ quả cho project|
|---|---|
|App giao tiếp trực tiếp với Firebase|Máy chạy Python của nhóm không nằm trên đường đi của bất kỳ thao tác vận hành nào. Hai thiết bị sign-in độc lập dùng chung Firestore. Demo cục bộ có thể dùng Firebase Emulator Suite.|
|Ràng buộc nhiều document do Rules kiểm tra|Một request hoặc ticket biểu diễn tối đa hai cuốn theo thứ tự. Mỗi thao tác có audit receipt bất biến. Các write phụ phải khớp write chính trong cùng commit. Chi tiết và ngân sách ở Transaction_Specification.md.|
|Quản trị danh tính qua công cụ tin cậy|Console hoặc script provisioning cục bộ tạo account và profile. Admin trong app quản lý catalog, policy, thanh lý và thực hiện nghiệp vụ Staff. Điều chỉnh identity, role và liên kết UID được thực hiện ngoài app.|
|Chi phí|Dùng Spark, Auth Email/Password và Firestore trong quota. Không triển khai Functions. Count availability phát sinh aggregation reads. Một checkout 2 cuốn không request gồm 6 writes, có request gồm 7. Các lookup của Rules cũng có thể tính phí đọc.|
|Tương thích dữ liệu|Giữ 16 entity logic, 14 collection nghiệp vụ, seed 94 document và cấu trúc catalog/copies của V2.1.1. Hai registry kỹ thuật tùy chọn cho ISBN/barcode. Wire format giao dịch mới xác thực được server-side.|
|Python/MySQL|Chỉ dùng làm converter, seeder được ủy quyền, test và mẫu tham chiếu. Admin SDK có thể bỏ qua Rules nên kết quả test bằng SDK này không chứng minh quyền của Swift client.|

Bản ADR này thay thế trạng thái “đề xuất B, chờ duyệt” của Task 01.1. Đã chạy Auth và Firestore Emulator qua JS SDK. Kết quả từng lớp ở Test_Report.md. Còn bước build và kiểm thử iOS trong Xcode theo Swift_Integration_Guide.md.

[Firebase Rules conditions](https://firebase.google.com/docs/firestore/security/rules-conditions) · [Atomic operations](https://firebase.google.com/docs/firestore/manage-data/transactions) · [Firestore quotas](https://firebase.google.com/docs/firestore/quotas)

## So sánh trước khi duyệt (Task 01.1)

Bảng dưới ghi nhận cơ sở so sánh ở thời điểm V2.1.1. Phạm vi A đã duyệt được mô tả ở đầu tài liệu.

|Tiêu chí|A · SwiftUI → Firebase Auth + Firestore SDK, Rules và transactions|B · SwiftUI + Firebase Auth → Python API trên máy nhóm → Firestore|
|---|---|---|
|Security|Mỗi client có thể tự tạo request ngoài UI. Phải chứng minh vai trò, chủ sở hữu, số tiền và mọi thay đổi liên quan bằng Rules. Client SDK không thể thực hiện an toàn toàn bộ tác vụ quản trị tài khoản Auth người khác.|API nhận ID token qua HTTPS, xác minh token đúng project, suy UID, đọc role/active và kiểm tra ownership trên từng command. SDK máy chủ bỏ qua Rules nên IAM và kiểm tra ở API là bắt buộc. Credential chỉ ở máy nhóm.|
|Data integrity|Transactions bảo vệ khỏi partial writes. Các bất biến xuyên copy/item/header/payment cần getAfter và kiểm tra tập thay đổi. Rules không có vòng lặp tổng quát. Giỏ nhiều đầu sách cần chứng minh lại giới hạn truy cập Rules cho từng batch.|Tính tiền theo snapshot, khóa cạnh tranh bằng transaction, ghi audit và receipt cùng commit. Có thể tái sử dụng quy tắc ngày và test Python. Vẫn phải test contention, replay và cúp mạng sau commit.|
|Implementation complexity|Ít thành phần phải chạy. Phần phức tạp dồn vào Rules và việc thiết kế lại quyền ghi theo từng nghiệp vụ. Các Rules hiện chỉ cho cập nhật preferences.|Thêm API, xác minh token, cấu hình LAN/TLS, quản lý tiến trình. Có thể giữ các quyền đọc hiện tại và tái dùng mẫu giao dịch Python.|
|Development time|Nhanh cho catalog và summary. Phần checkout nhiều cuốn, phạt, đổi quyền và negative tests sẽ chiếm phần lớn thời gian còn lại.|Có thêm việc dựng endpoint đầu tiên. Dự kiến ít việc thiết kế lại hơn cho toàn bộ ba role nhờ đã có checkout, confirm và renew tham chiếu. Đây là đánh giá theo scope, chưa đo lịch triển khai.|
|Demo reliability|Có Internet và Firebase thì không phụ thuộc laptop nhóm. Firestore transaction thất bại khi offline.|Lệnh ghi phụ thuộc API còn chạy và điện thoại truy cập được máy chủ. Dùng cùng LAN, địa chỉ ổn định, TLS được thiết bị tin cậy, rehearsal bằng hai thiết bị. Có thể demo riêng bằng Auth/Firestore emulator và dữ liệu giả nếu đã cấu hình trước.|
|Multi-device|Các điện thoại truy cập cùng project qua Internet. Firestore xử lý đồng thời. Không cần cùng LAN.|Client có thể đọc Firestore trực tiếp theo Rules. Để ghi, từng máy phải đến được HTTPS API. localhost trên điện thoại là chính điện thoại. Khi ra khỏi LAN cần phương án kết nối được duyệt.|
|Spark compatibility|Auth/Firestore trong quota Spark. Rules có tối đa 20 lần truy cập document phụ cho multi-operation và tối đa 10 cho mỗi operation, có cache một số lookup.|Máy nhóm tự chạy Python, dùng Firestore trên Spark. Không phụ thuộc việc deploy Cloud Functions for Firebase vốn cần Blaze. Quota đọc/ghi vẫn áp dụng cho backend.|
|Chi phí|Không thêm host API. Chi phí thực tế phụ thuộc quota và query. Các lượt đọc phụ phục vụ Rules cũng cần tính.|Có thể dùng máy nhóm hiện có và Spark cho demo. Cần tính thời gian vận hành, điện, mạng và setup TLS. Không có phí Cloud Functions theo thiết kế này.|
|Đủ ba roles|Borrower đọc/tạo intent, Staff xử lý, Admin quản lý catalog có thể thiết kế bằng Rules. Vòng đời Firebase Auth account nhân viên vẫn cần tác nhân quản trị tin cậy hoặc thao tác Console đã phân quyền. Chỉ thay role UI không đủ.|Có thể triển khai cả Borrower, Staff, Admin với command theo role, gồm thao tác Auth quản trị chỉ cho Admin. Hiện chỉ có tham chiếu database, chưa có API đủ ba role.|

