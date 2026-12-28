# Library Management · SwiftUI + Firebase

Bản tích hợp A, B, C và đăng ký bạn đọc. Mở `LibraryManagement/LibraryManagement.xcodeproj`, chọn iPhone Simulator và nhấn ⌘R. [Xem hướng dẫn chạy thử, phạm vi và kết quả kiểm tra](docs/MemberC_Integration.md).

**Cập nhật danh mục** — Ở vai trò Admin, vào **Sách → Thể loại** để tạo và lọc thể loại hoặc **Sách → Tác giả** để tạo tác giả và bổ sung năm sinh. Thêm hoặc sửa đầu sách bằng cách chọn một thể loại và một hay nhiều tác giả theo thứ tự trên bìa. [Cách nhập và kiểm tra](docs/MemberC_Integration.md#nhập-danh-mục).

---

# Library Management · Database Foundation V2.1.1 + Task 02

Ứng dụng iOS dùng SwiftUI, MVVM, Firebase Apple SDK, Firebase Authentication và Cloud Firestore trên Spark. Swift Service Layer gửi lệnh trực tiếp và Firestore Rules quyết định quyền commit. Nhóm đã duyệt phương án A. Gói này gồm cấu hình, tài liệu, test và hai thao tác Swift mẫu. Đã chạy Auth và Firestore Emulator với JS SDK. Xcode và Firebase thật chưa được kiểm thử.

## Đọc và chạy

|Mục đích|Tài liệu hoặc mã|
|---|---|
|Quyết định kiến trúc, thay đổi so với V2.1.1|[Architecture_Decision_Record.md](docs/Architecture_Decision_Record.md), [CHANGELOG.md](CHANGELOG.md)|
|16 nghiệp vụ, cách gom commit, hạn mức tra cứu|[Transaction_Specification.md](docs/Transaction_Specification.md), [Security_Rules_Design.md](docs/Security_Rules_Design.md)|
|Kết nối Xcode, Codable, field types, query và retry|[Swift_Integration_Guide.md](docs/Swift_Integration_Guide.md), [Swift_Model_Mapping.md](docs/Swift_Model_Mapping.md), [DirectLoanService.swift](swift/DirectLoanService.swift)|
|Chạy ba tài khoản demo, đăng nhập và chuyển phiên|[Demo_Account_Setup.md](docs/Demo_Account_Setup.md)|
|Phân biệt kết quả offline, Auth, Rules và SDK|[Test_Report.md](docs/Test_Report.md)|
|Thiết kế dữ liệu và lịch sử V2.1.1|[Firestore_Data_Model.md](docs/Firestore_Data_Model.md), [Business_Rules.md](docs/Business_Rules.md), [Database_Design_V2.1.md](docs/Database_Design_V2.1.md), [Review_Response.md](docs/Review_Response.md)|

## Firebase Emulator

Từ thư mục này, dùng Node.js 22 LTS hoặc 24, Java 21 và npm. Lần đầu cài đặt cần truy cập registry npm và nguồn tải Firestore emulator. Dừng phiên emulator demo đang sử dụng cổng 8080/9099 trước khi chạy suite.

```shell
npm ci
npm run test:firebase
```

Lệnh chạy lần lượt phép thử giới hạn truy cập, Auth Email/Password và bộ Rules nghiệp vụ trên project giả demo-library-v21. Firebase CLI và JS SDK là dev dependency. Các test dùng database emulator riêng cho kiểm thử và tự thiết lập lại dữ liệu. Để mở một phiên demo tương tác dùng hướng dẫn tài khoản trong bảng trên.

## Công cụ dữ liệu V2.1.1

Giữ 16 entity logic, 14 collection nghiệp vụ, 94 seed document và 80 tài sản vật lý. Chạy từ gốc gói bằng Python 3.10+.

```shell
python scripts/validate_data.py
python scripts/seed_firebase.py --dry-run
python -m unittest discover -s tests -v
python scripts/migrate_mysql.py "/path/to/database_setup.sql" --out ./migration-output
```

Hai registry ISBN/barcode chỉ phát sinh khi cấp mã đã xác minh. Thông tin ấn bản tham khảo vẫn ở docs/Metadata_Reference.json. Script Firestore Python cũ dùng server SDK bypass Rules, chỉ dành cho đối chiếu trên fixture V2.1.1 biệt lập.

Trên MySQL 8.0.16+ cục bộ có database library_management_v21 **chưa tồn tại**, có thể kiểm chứng schema SQL độc lập bằng Bash hoặc Command Prompt.

```shell
mysql -u test_operator -p < sql/schema_v2.sql
mysql -u test_operator -p < sql/seed_v2.sql
mysql -u test_operator -p < sql/validation_tests.sql
mysql -u test_operator -p < sql/queries_v2.sql
python -m pip install PyMySQL cryptography
python tests/mysql8_review_smoke.py --user test_operator --port 3306
```

Script cuối hỏi mật khẩu qua terminal và rollback fixture. SQL, migration và các seed giữ nguyên từ V2.1.1. Chưa có bản phát hành Rules, indexes, dữ liệu hoặc ứng dụng lên project thật.
