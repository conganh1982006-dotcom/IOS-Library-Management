# Test report · Task 02 · 12/12/2026

|Lớp kiểm thử|Kết quả cuối|Phạm vi|
|---|---|---|
|Firebase Emulator Suite|**16 PASS · 0 FAIL · 0 SKIPPED**|14 test Rules nghiệp vụ với client JS, 1 test sign-in Email/Password qua Auth Emulator, 1 phép thử riêng về giới hạn tra cứu trên một lần đọc.|
|Provisioning demo|**PASS**|Chạy hai lần khi cả hai emulator đang mở. Ba cặp email/UID trùng ở hai lần chạy, script hoàn tất cả lần nạp seed và lần chạy lại. Kiểm tra riêng ngoài 16 test.|
|Python unittest|**36 PASS · 0 FAIL · 1 SKIPPED**|32 ca foundation trên dữ liệu thử và 4 ca biểu thức V1. Test Firestore server SDK V2.1.1 là opt-in, tách khỏi phép thử quyền client.|
|Seed và migration|**PASS**|Validator và dry-run đọc 94 document gồm 5 book, 4 author, 4 category, 80 copy và settings/default. Tái tạo ba file từ SQL V1 khớp từng byte với seed SQL, JSON và manifest. Tất cả script Python trong scripts/ và các file SQL khớp bản V2.1.1.|
|Swift/SwiftUI, Xcode và hai thiết bị iOS|**NOT TESTED**|Môi trường Linux thiếu Xcode và Swift toolchain. Đã có mã mẫu và trình tự kiểm thử tích hợp trong Swift_Integration_Guide.md.|
|MySQL 8 native|**NOT TESTED**|Thiếu MySQL Server/client. DDL, seed và smoke test giữ ở mức tham chiếu. Các lệnh MySQL trong README dùng trên instance test cục bộ.|
|Firebase thật, triển khai indexes, billing hoặc tải cao|**NOT TESTED**|Chỉ sử dụng demo-library-v21 trên loopback. Emulator không xác nhận index composite đã build trên cloud, số lượt đọc tính phí hay giới hạn tải thật.|

**Môi trường đã chạy.** Node 24.24.0, Java 21, firebase-tools 14.27.0, Firestore Emulator 1.19.8, firebase JS 12.19.0, @firebase/rules-unit-testing 5.0.2, Python 3.12.16. Fingerprint dry-run của manifest là `49fab10ba0c58c31666379eb148893561195cf2bfca6be7faf65eb4b93933e2b`.

## Kết quả trên Emulator

|Ca|Quan sát|Kết quả|
|---|---|---|
|1 · Giới hạn một thao tác|Phép thử engine biệt lập dùng 10 đường dẫn tồn tại khác nhau thì được đọc, 11 bị từ chối. Khôi phục Rules ứng dụng sau phép thử.|PASS|
|2 · Auth|Đăng ký rồi đăng nhập lại ba identity bằng mật khẩu tạm. Borrower không đọc được copy BORROWED, hai role nội bộ đọc được. Sign-out mất quyền.|PASS|
|3 · Ownership|Chặn tự cấp role, đổi borrowerId, truy vấn không lọc chủ, tạo thay người khác và sửa audit. Chủ hủy được request. Staff từ chối được request.|PASS|
|4 · Checkout có request|Thiếu lần lượt từng write đều bị chặn. Khi một cuốn đã được lấy, request vẫn APPROVED. Thay cuốn cùng đầu thành công, request FULFILLED, count phản ánh tồn kho.|PASS|
|5 · Hai cuốn cùng đầu|Chỉ một checkout khi tranh cùng copy thành công. Batch trả hai cuốn thiếu một write bị chặn, đủ write thì commit.|PASS|
|6 · Gia hạn và trả trễ|Replay cùng hạn cũ trả kết quả trước. Chặn sửa hạn gốc và gia hạn trễ. Phải ghi đúng 6.000 VND theo snapshot dù đã đổi policy. Item còn lại vẫn ACTIVE.|PASS|
|7 · Hỏng và sửa|Báo hai copy, thêm một issue cùng copy, bắt đầu sửa, chặn hồi kho sớm và chặn resolve lần nữa.|PASS|
|8 · Tiền và thanh lý|Trả hỏng, báo mất, lập hai loại fine, xác nhận khác UID, chặn tự xác nhận và vượt số dư, miễn phần còn lại, thanh lý.|PASS|
|9 · Quản lý|Quyền catalog, borrower, metadata, barcode claim và policy có lịch sử trước/sau.|PASS|
|10 · Giới hạn batch|12 và 19 cặp category + audit được ghi. 20 cặp bị từ chối. Kiểm tra hai đầu lô đều chưa được lưu.|PASS|
|11 · Đúng ngày hạn|Hai intent khác ID cùng dựa vào một hạn, đúng một thay đổi. Chặn renew sau khi đóng.|PASS|
|12 · Trả trễ kèm hỏng|Mỗi write đều bắt buộc, gồm issue và 12.000 VND sau 11 ngày trễ.|PASS|
|13 · Hai phiên trùng ID|Phiên thứ hai commit trước. Đọc lại biên nhận của lệnh trùng, kiểm tra hạn chỉ tăng một lần.|PASS|
|14 · Dữ liệu trái quyền|Chặn tài khoản chưa cấp profile, role tự khai, sai chủ, thay policy trên ticket, sai ngày, dư field, lý do trống và thanh lý khi còn đang mượn.|PASS|
|15 · ISBN và catalog|Chặn titleKey sai, tham chiếu thiếu/trùng, số trang âm, thay availableCount, ISBN chưa claim hoặc trùng và checkout sách đã archive.|PASS|
|16 · Transaction tự retry|Phiên khác đổi profile đang đọc. SDK chạy lại callback, đọc giá trị mới và ghi đúng một lần gia hạn.|PASS|

Các dòng PERMISSION_DENIED trong log xuất hiện khi test kiểm quyền từ chối. Tiêu chí nghiệm thu là kết quả assertion cho cả đường thành công và thất bại. Test tạo fixture ngày quá hạn bằng context đặc quyền trong emulator. Thao tác cần xác minh luôn chạy bằng client SDK sau bước chuẩn bị. Một số ca gom nhiều assertion có liên quan vào một test.

## Các lỗi đã gặp khi kiểm thử

- Firestore compiler đọc phép chia viết liền như một đoạn path. Đã sửa cú pháp tính library day và nạp lại Rules thành công.
- Dự đoán 12 cặp danh mục + audit sẽ bị từ chối là sai trên Emulator 1.19.8. Đã giữ ca 12, kiểm thêm cặp biên 19/20 và tách phép thử 10/11 trên một thao tác. Con số 19 lookup cho checkout hai cuốn có request trong tài liệu transaction là ước lượng tĩnh. Đã xác nhận lô thực sự commit được.
- Khi hai thiết bị cùng gửi một commandId, Rules có thể từ chối lượt thứ hai trước khi SDK xử lý xung đột. Mẫu Swift và test JS đọc lại receipt từ server, xác minh actor, loại thao tác, đích và hạn trước khi trả kết quả. Ca retry tự động do thay đổi tài liệu đọc được kiểm riêng.

## Chạy lại

Từ thư mục có package.json, dùng Node 22 LTS hoặc 24 và Java 21. Đóng emulator demo đang mở trước khi chạy. Suite dùng database cục bộ, thay Rules phục vụ phép thử access limit rồi khôi phục và reset fixture trong môi trường này.

```shell
npm ci
npm run test:firebase
python -m unittest discover -s tests -v
python scripts/validate_data.py
python scripts/seed_firebase.py --dry-run
```

Để kiểm tra script cấp tài khoản, làm theo [Demo_Account_Setup.md](Demo_Account_Setup.md). Chạy lệnh provision hai lần trong cùng phiên với cùng mật khẩu rồi đối chiếu UID. Để so sánh migration dùng lệnh migrate_mysql.py trong README, sau đó so ba file đầu ra theo đúng relative path với gói gốc.

## Chi tiết các ca SQL offline kế thừa từ Task 01.1

Chạy Python 3.12, SQLite với foreign_keys=ON, file database tạm cho mỗi ca, hai connection thật ở ca cạnh tranh. Adapter đọc chính schema_v2.sql và seed_v2.sql, bỏ CREATE DATABASE/USE/engine setting, thay CHAR_LENGTH bằng length và START TRANSACTION bằng BEGIN. Giữ các PK/FK, CHECK, UNIQUE và generated column. Test adapter dịch trigger giữ original_due_date thành trigger SQLite từ chối đổi hạn gốc. MySQL trigger giữ giá trị OLD khi câu UPDATE gửi giá trị khác. SQLite dùng BEGIN IMMEDIATE để serialize writers; service MySQL khai báo READ COMMITTED và SELECT … FOR UPDATE. Hai engine có cơ chế khóa khác nhau. Các test về Auth trong Python kiểm tra service role/ownership bằng fixture, không kiểm tra token Firebase hoặc engine Rules.

|#|Trường hợp yêu cầu|Bằng chứng quan sát|Kết quả / lớp|
|---:|---|---|---|
|1|Mượn một cuốn|AST0001 còn 14 thay vì 15, copy BORROWED|PASS · SQL offline|
|2|Nhiều đầu sách|Hai copy khác đầu sách nằm cùng một ticket|PASS · SQL offline|
|3|Nhiều cuốn cùng đầu sách|Hai loan item, availability giảm 2|PASS · SQL offline|
|4|Tranh cùng Copy ID|Hai thread/connection cùng bắt đầu tại barrier. Một commit, một conflict, một ACTIVE item|PASS · SQLite concurrency|
|5|Trả một phần|Cuốn A AVAILABLE, cuốn B vẫn BORROWED|PASS · SQL offline|
|6|Gia hạn từng item|A đến 22/01, B còn 15/01, policy sửa sau checkout không đổi snapshot|PASS · SQL offline|
|7|Trả quá hạn|11 ngày trễ trả 12.000 VND dù policy hiện tại đã sửa|PASS · SQL offline|
|8|Trả hỏng|Loan đóng, copy DAMAGED, issue trỏ đúng item|PASS · SQL offline|
|9|Hỏng nhiều cuốn|Cùng batch, tổng hỏng 2. Xử lý một cuốn còn 1|PASS · SQL offline|
|10|Nhiều issue/copy|2 issue chỉ đếm 1 copy. Chưa hết issue vẫn DAMAGED|PASS · SQL offline|
|11|Xác nhận sửa hai lần|Lượt sau trả no-op, tổng available vẫn 80|PASS · SQL offline|
|12|Thanh lý|RETIRED giữ nguyên khi đóng issue. Checkout bị chặn|PASS · SQL offline|
|13|Trả một phần khoản phạt|Nợ 10.000, trả 4.000, còn 6.000|PASS · SQL offline|
|14|Trả hết và replay|Nợ còn 0, cùng ID chỉ có một payment|PASS · SQL offline|
|15|Trả quá số nợ|Chặn khi khởi tạo và khi hai PENDING cùng cố dùng số dư|PASS · SQL offline|
|16|Mã trùng|Sinh thử 1.000 UUID khác nhau, ép trùng ticketId bị PK từ chối, kho không đổi|PASS · SQL offline|
|17|Rollback|Cuốn đầu hợp lệ, cuốn sau đã mượn. Ticket, item, cập nhật kho, audit mới đều rollback|PASS · SQL offline|
|18|Sai quyền|Borrower không thể checkout, retire, confirm hoặc gửi yêu cầu cho người khác|PASS · service SQL, xem suite Emulator bên trên để kiểm Rules|
|19|Tồn đổi sau approve|Request còn APPROVED sau thất bại; từ chối đầu khác; cùng đầu còn cuốn khác bàn giao được|PASS · SQL offline|
|20|Chạy migration nhiều lần|Hai lần convert bằng nhau. Seeder chạy với store giả lập create-only lần 2 tạo 0, verify đủ 4 path fixture. Dump thật cũng được convert hai lần ở CLI|PASS · offline + test double|

**Sáu test foundation bổ sung** gồm miễn giảm sau thanh toán, project/manifest allowlist và từ chối ghi đè dữ liệu đổi, uniqueness ACTIVE xuyên hai ticket và cho mượn lại sau trả, cách ly lịch sử không xác định, retry gia hạn cùng commandId và cập nhật policy theo quyền, rollback trả theo lô và chốt mất sách. Xem tên test 21–26 trong test_foundation.py. Bốn ca xác nhận V1 ở Legacy_Database_Audit.md.

## Task 01.1 · kết quả của sáu ca regression mới

|#|Ca|Kết quả đã chạy|
|---|---|---|
|27|Đúng kịch bản Independent Review; retry gia hạn muộn và retry trả.|PASS. Hạn 15/01 không đổi. Trả 21/01 có một fine 6.000.|
|28|Gia hạn sát hạn, replay sau hạn mới, request cũ với commandId mới, gia hạn lần hai, trả trễ sau gia hạn.|PASS. Lịch sử 15→22→29/01. Original luôn là 15/01. Trả 30/01 phát sinh 1.000.|
|29|Hai item, bậc 0/1/10/11 ngày, thay policy, trả một item, trả một phần nợ và miễn giảm.|PASS. Trước close không có fine. Sau đó outstanding và estimated độc lập. Chặn xem người khác và chặn ghi overdue thủ công.|
|30|Hai kết nối gửi hai ý định dựa trên cùng hạn.|PASS trên SQLite: chỉ tăng renewals một lần.|
|31|Barcode có số 0 đầu/trùng; timestamp và lý do từ chối; cấp độ hỏng, chi phí sửa.|PASS. Chi phí sửa không tạo khoản phạt.|
|32|Chèn năm xuất bản, portrait URL hay barcode chưa xác minh vào bộ seed.|PASS. Validator từ chối; seed sạch giữ 94 document.|

