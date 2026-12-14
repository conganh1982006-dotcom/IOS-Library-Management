# Library Management System V2.1 · database foundation

Làm việc trong thư mục độc lập này. Firestore là kho chính của app iOS. MySQL là schema tham chiếu. Bắt đầu ở README và docs/Business_Rules.md. Khi thay đổi một entity, sửa dictionary, relationship specification, model Firestore, test và migration nếu liên quan.

- Giữ tài sản theo Copy ID. Checkout chỉ sau khi kiểm tra lại toàn bộ giỏ. Một active loan mỗi cuốn.
- Mọi số tiền là VND nguyên. Bảo vệ audit, policy snapshot, payment idempotency và chuyển trạng thái một lần.
- Swift Service Layer ghi qua Firebase client SDK. Bảo vệ mỗi command bằng Firestore Rules, Auth UID, role active, ownership, receipt và kiểm tra document liên quan trước/sau commit.
- Chạy test offline mặc định. Mọi kết quả phải ghi đúng lớp thực thi. Demo clock chỉ trong demo biệt lập.
- Repository Java và dump gốc chỉ dùng để đọc. Không chạy reset SQL V1. Không đưa PII, password hay credential vào seed hoặc git. Upload thật và đổi billing cần quyết định riêng của chủ dự án.
