# Ba tài khoản demo trên Emulator

Mỗi vai trò sử dụng một tài khoản Email/Password có UID riêng. Tên miền email minh họa bên dưới chỉ dùng cục bộ. Mật khẩu do người chạy chọn.

|Tài khoản|Email trên emulator|Profile users/{uid}|Phép thử|
|---|---|---|---|
|Borrower Demo|borrower@library.example|role BORROWER, active true, borrowerId demo-borrower|Gửi yêu cầu, xem phiếu/nợ của mình, khởi tạo payment PENDING|
|Staff Demo|staff@library.example|role STAFF, active true, borrowerId null|Duyệt yêu cầu, quét copy, nhận trả, xác nhận payment do Borrower khởi tạo|
|Admin Demo|admin@library.example|role ADMIN, active true, borrowerId null|Đổi policy, sửa danh mục, thanh lý, xác nhận payment do Staff khởi tạo|

## Tạo dữ liệu demo cục bộ

Tại thư mục có package.json, dùng Node.js 22 LTS hoặc 24, Java 21 và npm. Cài dependencies và khởi động Auth cùng Firestore trong terminal thứ nhất. Lần đầu CLI cần tải emulator. Giữ terminal này mở khi demo.

```shell
npm ci
npm run demo:emulators
```

Mở **terminal thứ hai** trong cùng thư mục. Với Bash trên macOS/Linux hoặc Git Bash, nhập lần lượt ba mật khẩu (ít nhất 6 ký tự). Script chỉ chấp nhận hai host loopback và project demo-library-v21.

```bash
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
export FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099
for role in BORROWER STAFF ADMIN; do
  read -rs -p "Password for $role: " pass
  echo
  export "LMS_DEMO_${role}_PASSWORD=$pass"
done
npm run demo:provision
unset pass LMS_DEMO_BORROWER_PASSWORD LMS_DEMO_STAFF_PASSWORD LMS_DEMO_ADMIN_PASSWORD
```

Trong PowerShell, thay toàn bộ khối Bash bằng các lệnh sau.

```powershell
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
foreach ($role in 'BORROWER','STAFF','ADMIN') {
  $inputSecret = Read-Host "Password for $role" -AsSecureString
  [Environment]::SetEnvironmentVariable("LMS_DEMO_${role}_PASSWORD", [Net.NetworkCredential]::new('', $inputSecret).Password, 'Process')
}
npm run demo:provision
foreach ($role in 'BORROWER','STAFF','ADMIN') {
  [Environment]::SetEnvironmentVariable("LMS_DEMO_${role}_PASSWORD", $null, 'Process')
}
```

Script lấy UID do Auth cấp, tạo users/{uid} và liên kết hai chiều giữa Borrower Demo và borrowers/demo-borrower. Sau đó script bổ sung các document còn thiếu trong seed 94 document. Chạy lại trong cùng phiên emulator bằng đúng mật khẩu sẽ tái dùng identity và giữ giao dịch demo. Nếu thấy liên kết hiện có trỏ sang UID khác, script dừng. Emulator mặc định mất dữ liệu khi tắt. Để chạy test, dừng phiên demo rồi dùng npm run test:firebase. Suite tự khởi động môi trường test và xóa fixture của nó sau mỗi vòng thiết lập.

## Đăng nhập từ iOS Simulator

Ở cấu hình Debug, chọn FirebaseApp với projectID demo-library-v21. Cấu hình hai SDK trước lần đọc, nghe hoặc ghi đầu tiên. Ví dụ sau khởi tạo app mặc định riêng cho môi trường local. Chỉ chạy nhánh này một lần khi khởi động app.

```swift
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

let options = FirebaseOptions(googleAppID: "1:123456789:ios:abcdef0123456789", gcmSenderID: "123456789")
options.projectID = "demo-library-v21"
options.apiKey = "local-emulator"
FirebaseApp.configure(options: options)
Auth.auth().useEmulator(withHost: "127.0.0.1", port: 9099)
let db = Firestore.firestore()
let settings = db.settings
settings.host = "127.0.0.1:8080"
settings.isSSLEnabled = false
settings.cacheSettings = MemoryCacheSettings()
db.settings = settings
```

Chọn tài khoản demo trên màn hình đăng nhập, nhập mật khẩu và dùng signIn(withEmail:password:). Sau mỗi lần đổi, tháo listener cũ, xóa dữ liệu hiển thị, signOut rồi signIn và đọc users/{current.uid} từ server. Nếu profile chưa được cấp, bị vô hiệu hoặc không khớp Borrower, dừng ở màn hình đăng nhập. Nút đổi vai chỉ chọn account tiếp theo. Xác nhận chuyển vai bằng một nghiệp vụ riêng của từng role trong bảng trên. Để kiểm tranh cùng copy trên một máy Mac, dùng hai iOS Simulator với hai phiên đăng nhập. Cấu hình loopback này dành cho simulator trên máy chạy emulator.

## Lựa chọn Console khi chủ dự án cho phép dùng Firebase thật

Người quản trị dự án bật Email/Password và tạo ba tài khoản trong Authentication, chép UID thật của từng tài khoản vào document ID trong users. Tạo field role, active, displayName, borrowerId giống bảng trên. Riêng Borrower, cấp một hồ sơ borrowers/{borrowerId} có uid của tài khoản, active true và displayName. Kiểm tra cả hai chiều, không cấp cùng borrowerId cho hai người. Dùng email demo do nhóm kiểm soát và bàn giao mật khẩu riêng. Quyền quản trị Console thuộc người có IAM phù hợp. Quyền ADMIN trong app chỉ cho nghiệp vụ thư viện. Bản bàn giao này chưa tạo tài khoản hoặc ghi dữ liệu trên project thật.

[Firebase Auth Emulator](https://firebase.google.com/docs/emulator-suite/connect_auth) · [Firestore Emulator](https://firebase.google.com/docs/emulator-suite/connect_firestore)
