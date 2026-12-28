# Member C · Hướng dẫn tích hợp và chạy thử

Dựa trên nhánh `main` tại `9b448ca256938521d545c773faee66e15a5c6c83` của [IOS-Library-Management](https://github.com/conganh1982006-dotcom/IOS-Library-Management). Bản ZIP đã ghép A, B, C và đăng ký bạn đọc. Tài liệu cũ ở thư mục docs có thể chỉ mô tả phiên bản database ban đầu.

## Chạy trên Mac

1. Giải nén vào thư mục mới. Mở `LibraryManagement/LibraryManagement.xcodeproj`. Nếu thấy hai project cùng tên trong Recent, dùng Finder mở trực tiếp bản mới.
2. Chọn scheme **LibraryManagement** và một **iPhone Simulator** chạy iOS 18.6 trở lên. Đợi Swift Package Manager tải các gói, nhấn ⌘R. Bản này dùng project.pbxproj và thư mục tự đồng bộ. Không thêm thư mục Sources cũ của C hoặc kéo tests vào target.
3. Dùng tài khoản Firebase của nhóm. Cấu hình mặc định vẫn kết nối dự án chung. Các thao tác lưu từ app sẽ ghi thật. Nếu chỉ kiểm tra build, từ thư mục gốc chạy `bash scripts/check_member_c_ios.sh` trên Mac. Lệnh build cho Simulator và không mở app.
4. Khi đăng nhập trên hai thiết bị, kéo trang xuống hoặc chuyển tab để tải lại dữ liệu.

## Nhập danh mục

1. Đăng nhập **Admin**, chọn **Books → Categories** (Sách → Thể loại). Nhập tên, bấm **Create category**. Chạm vào một thể loại để xem các đầu sách, kể cả sách đang ẩn. Chạm dấu × để bỏ lọc. Ứng dụng kiểm tra trùng tên sau khi chuẩn hóa khoảng trắng, chữ hoa thường và các cặp tên Anh–Việt có sẵn. Những danh mục cũ vẫn giữ nguyên mã.
2. Chọn **Books → Authors → New author**. Nhập họ tên và năm sinh nếu biết. Có thể để trống năm. Để thêm hoặc sửa năm sinh, chọn người trong danh sách. Thay đổi này áp dụng cho mọi sách gắn với người đó. Tìm bằng tên, năm hoặc mã. Nếu hai người trùng cả tên và năm sinh, kiểm tra lại rồi xác nhận **This is a different person** khi họ thật sự khác nhau. App thêm mã phân biệt bên cạnh tên.
3. Chọn **Add a new book** hoặc chạm vào một đầu sách. Trong **Authors**, bấm dấu + bên cạnh từng người theo thứ tự trên bìa rồi **Done**. Dấu − chỉ bỏ người khỏi danh sách đang chọn. Muốn đổi thứ tự, bỏ chọn rồi thêm lại. Trong **Category**, chọn một thể loại. Cả hai danh sách đều có nút tạo mới riêng. Khi tạo thành công, mục mới được chọn và bản nháp sách vẫn còn. Hủy sách sau đó vẫn giữ tác giả và thể loại đã tạo.
4. Điền tên, tóm tắt và số cuốn rồi lưu. Mở chi tiết ở tài khoản bạn đọc để xem tác giả kèm năm sinh. Kiểm tra tìm theo tên đồng tác giả, năm sinh và lọc thể loại. Đầu sách mới cần ít nhất một tác giả và một thể loại đang dùng. Khi sửa sách cũ thiếu liên kết, chọn lại mục còn thiếu.
5. Dữ liệu dùng lại các trường có sẵn trên Firestore. Một cuốn có một `categoryId` và một mảng `authorIds` có thứ tự. Mỗi tác giả có `birthYear` là số nguyên hoặc null. Không bắt buộc nhập năm, không suy danh tính từ họ tên, không tách tên theo dấu phẩy. Không cần đổi schema, seed hay Rules so với bản ABC.

**Khi mạng bị gián đoạn** — Rules của bản ABC cho thêm tối đa hai mã tác giả mới mỗi lần ghi đầu sách. App tự chia nhóm khi cần, giữ sách mới ở trạng thái ẩn cho đến khi lưu đủ tác giả. Khi sửa sách cũ, các lần ghi giữa chừng có thể đã nối thêm tác giả. Tác giả, thể loại và từng bản sao cũng lưu riêng. Chọn **Thử lại** ngay trong thông báo nếu có để tái sử dụng biên nhận. Nếu đã thoát app, tải lại danh sách, tìm cả sách ẩn, kiểm tra tác giả và số bản sao trước khi tạo thêm.

## Các ca thử nên làm bằng dữ liệu demo

|Vai trò|Thao tác|Kỳ vọng|
|---|---|---|
|Admin|Tất cả sách → Thêm sách mới. Chọn 3 tác giả (2 người trùng tên), chọn thể loại, nhập tóm tắt và 2 cuốn.|Có 2 Copy ID riêng. Sửa tên rồi tải lại vẫn giữ metadata ấn bản.|
|Admin|Tạo một thể loại riêng rồi thử lại với tên khác chữ hoa và khoảng trắng.|Lần thứ hai bị chặn. Chưa có sách nào được tự tạo.|
|Admin|Tạo hai người cùng tên, cùng năm. Cập nhật năm một người và mở lại sách.|Hai mã vẫn riêng biệt. Mọi đầu sách liên kết đúng tác giả và thứ tự.|
|Staff|Kho sách → Báo hư. Chọn 2 cuốn, nhập lý do riêng.|Một lần lưu cho cả hai. Bảng hư hỏng đếm 2 ở đầu sách đó.|
|Staff / Admin|Kho sách hoặc Tổng quan → Cần sửa. Bấm tên sách, chọn Chi tiết. Thêm lỗi thứ hai cho một cuốn rồi xử lý lỗi đầu.|Mỗi lỗi có phiếu riêng. Chỉ khi hết lỗi, cuốn mới trở lại AVAILABLE. Chi phí sửa không tự biến thành phí phạt.|
|Staff|Đang mượn → Hỏng hoặc Đã mất, sau đó Cài đặt → Nghiệp vụ thư viện → Phí mất và hư hỏng.|Chỉ lập một phí cho cùng lỗi hoặc lượt mất. Phí trễ đã chốt dùng chính sách tại ngày giao sách.|
|Borrower|Mục sách đang mượn → Trả tiền, nhập số nhỏ hơn hoặc bằng nợ đã chốt.|Khoản chờ xác nhận chưa giảm nợ. Phí tạm tính được tách riêng.|
|Staff / Admin|Yêu cầu hoặc Tổng quan → Còn nợ phí. Xác nhận bằng tài khoản khác người tạo.|Dư nợ giảm đúng số tiền một lần. Nếu chưa thu tiền, để khoản ở trạng thái chờ. Rules hiện tại không hỗ trợ từ chối khoản thanh toán.|
|Admin|Còn nợ phí → Miễn giảm cho từng khoản không có giao dịch chờ. Nhập tiền và lý do.|Giữ số gốc, tăng số miễn và có biên nhận.|
|Staff / Admin|Cài đặt → Nghiệp vụ thư viện → Thẻ bạn đọc. Tìm theo tên, ID, số điện thoại.|Tạo và sửa thẻ tại quầy. Khóa thẻ chỉ chặn mượn theo thẻ. Tài khoản Auth và quyền hệ thống do luồng đăng ký hoặc quản trị đảm nhiệm.|
|Admin|Cài đặt → Mượn sách → Lưu. Kiểm tra phiếu cũ và tạo phiếu mới.|Quy định mới áp dụng cho phiếu mới.|
|Mọi vai trò|Cài đặt → Đồng bộ giao diện. Đăng nhập lại.|Ngôn ngữ và chế độ tối được lưu theo UID. Giao diện Admin vẫn dùng nền tối theo thiết kế A.|

## Quyết định tích hợp

- Giữ MyApp, FirebaseBackend, LibraryStore và giao diện gốc A. B phụ trách yêu cầu, checkout, gia hạn, trả sách, trả hỏng và báo mất. C dùng các phiếu đã tạo để quản lý kho, hư hỏng, khoản phạt, thanh toán, chính sách và thẻ. Không khởi tạo Firebase lần hai.
- Phát hiện 11 tên trùng gồm Person, Book, Author, Category, BookCopy, CopyStatus, LoanItem, LoanTicket, Fine, CloseMode, SampleData. Dùng tiền tố MC ở các kiểu cần tách. Models.swift của C thành MemberCModels.swift. MCSampleData, MemoryStore, MCAuthService, MCLoanClosingService và BusinessTests nằm ngoài app, chỉ dùng cho kiểm thử. Hai màn hình/điều phối demo cũ của C được thay bằng các màn hình nghiệp vụ dùng phiên thật của A.
- Không đổi Rules, indexes, seed, project.pbxproj, plist hay package. Khi tạo bản sao, bỏ lastIssue thừa. Thẻ quầy tạo đúng 4 trường rồi cập nhật điện thoại nếu có. Đăng ký bằng email vẫn tạo thẻ riêng sau khi xác minh. Không ghép tự động thẻ quầy vào tài khoản đăng ký.
- Thanh toán mô phỏng. Nút chia sẻ lời nhắc mở bảng chia sẻ iOS để người dùng chọn nơi gửi. Không tự gửi email. Không triển khai server, không thay đổi gói Firebase.

## Kiểm thử đã thực hiện

- Swift 6.2.1 trên Linux, chế độ Swift 5. `swiftc -parse` đọc 61 file Swift của app. Kiểm tra tên file và kiểu cấp cao nhất, một @main và một lần FirebaseApp.configure().
- `bash scripts/test_member_c.sh` kiểm thử logic Swift trong bộ nhớ, 82/82. Đây có cả bản Auth và đóng phiếu mô phỏng riêng của C. Chương trình Integration.swift tiếp theo dùng trực tiếp LoanPlan của B và MemberCCommand của C.
- `npm ci` rồi `bash scripts/test_member_c.sh --emulator` chạy thêm Auth và Firestore Emulator trên demo-library-v21, 34/34. Cần Node.js, Java 21 và Swift 6.2+. Một bài trong số 34 chạy lại 35 giao dịch sinh từ Swift qua Firebase JS SDK với Rules của repo, gồm tạo thể loại, cập nhật năm sinh, tạo sách có 3 tác giả rồi sửa thành 4, trả hỏng trễ hạn từ B, xử lý hư hỏng, lập phí, trả một phần và miễn phần còn lại từ C. Số 35 là số giao dịch của ca tích hợp, không cộng vào số bài test.
- `python -m unittest discover -s tests -v` có 36 đạt, một ca server SDK cũ được bộ test chủ động bỏ qua. `python scripts/validate_data.py` kiểm tra 94 tài liệu mẫu cục bộ.
- Chưa build bằng Xcode, chưa chạy SwiftUI trên Simulator hoặc Firebase Apple SDK trên thiết bị. Mọi phép thử trên đây đều không ghi dữ liệu vào dự án thật.

## Dành cho người dùng Git

Gói **LibraryManagement-ABC-Catalog.zip** đã bao gồm trọn dự án. Chỉ dùng **Catalog-Authors.patch** nếu đang có đúng bản A+B+C trước cập nhật (nội dung của LibraryManagement-ABC.zip). Nếu chỉ có commit gốc 9b448ca, cần tích hợp bản Member C trước. Không áp dụng cả ZIP mới và patch vào cùng một thư mục.

Trong bản clone đã có A+B+C, kiểm tra `git status --short` và lưu công việc đang làm riêng trước khi áp dụng. Từ thư mục gốc của repo sạch, chạy từng bước và dừng nếu có lỗi.

```bash
git status --short
git switch -c feature/catalog-authors
git apply --check "$HOME/Downloads/Catalog-Authors.patch" && git apply "$HOME/Downloads/Catalog-Authors.patch"
git status --short
bash scripts/check_member_c_ios.sh
```

Chỉ commit sau khi kiểm tra trên Mac. Nếu Git báo xung đột, giữ bản đang làm và đối chiếu các tệp đã thay đổi.
