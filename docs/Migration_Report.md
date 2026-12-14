# Migration V1 → V2.1

Nguồn duy nhất cho bản ghi là database_setup.sql trong ZIP được cung cấp. SHA-256 nguồn: `bbb10a8c34a62ee51cb78e6abb46d70d508acc84826fc0849518155f007cd5d6`. Script đọc các INSERT theo danh sách cột trong dump và không kết nối V1. Không thực thi các DDL xóa/khởi tạo của file cũ. Đây là bộ chuyển đổi cho định dạng dump đã giao. Với export có stored procedures, escapes kiểu MySQL hoặc dữ liệu UPDATE khác định dạng, cần chuẩn hóa export và rà soát trước.

|V1|Đọc|V2.1 relational seed|Firestore public seed|
|---|---:|---|---:|
|authors|4|4 tác giả|4|
|categories|4|4 thể loại|4|
|books|5|5 đầu sách + 5 liên kết BookAuthors|5 đầu sách, gồm authorIds|
|inventory quantities|80 tổng, 80 khả dụng|80 BookCopies|80|
|borrowers|2|2 hồ sơ bí danh ổn định theo PK cũ, chưa liên kết UID|0|
|users|2|0. Hai tài khoản cũ cần cấp Auth UID riêng sau này.|0|
|transactions|0|0 loan tickets/items|0|
|damaged_books|0|0 issue|0|
|Chính sách mặc định|từ FineService/DAO|1 cấu hình|1|
|**Tổng bản ghi mới**||**101 dòng**|**94 document**|

### Bảng kiểm kê đầu sách

|Legacy book_id|Book ID|Đầu sách|Copy ID đầu → cuối|Số cuốn|
|---:|---|---|---|---:|
|1|THE0001|The Theory of Relativity|THE0001-001 → THE0001-020|20|
|2|AST0001|A Brief History of Time|AST0001-001 → AST0001-015|15|
|3|APP0001|Philosophiae Naturalis Principia Mathematica|APP0001-001 → APP0001-005|5|
|4|COM0001|Computing Machinery and Intelligence|COM0001-001 → COM0001-030|30|
|5|AST0002|Black Holes and Baby Universes|AST0002-001 → AST0002-010|10|

Copy ID là nhãn **mới ở thời điểm migration**. Tổng khả dụng trên dump đúng bằng tổng tồn của từng đầu sách. Cần đối chiếu và dán nhãn tài sản trước khi dùng với thư viện thật. Không gán Copy ID cho ví dụ phiếu ở trang 33 của PDF. Không suy đoán tình trạng vật lý, nhà xuất bản, ISBN, trang, ngôn ngữ hoặc mô tả.

**Mapping và riêng tư.** docs/migration_manifest.json lưu bảng đối chiếu từ PK cũ tới ID mới theo entity và các ngoại lệ. Borrower 1 và 2 lần lượt là borrower-1 và borrower-2. SQL bàn giao chỉ chứa bí danh, không có tên, email, số điện thoại hay borrower code cũ có thể suy ra từ thông tin cá nhân. Thông tin liên hệ gốc vẫn nằm trong nguồn do chủ dự án giữ. Nếu đã có quyền xử lý PII, script có tùy chọn xuất sidecar riêng trên máy của chủ dữ liệu, ở ngoài thư mục bàn giao. Tùy chọn này không được sử dụng trong lần chạy hiện tại. Script seeding chỉ nhận các collection catalog, copies và settings. Không import Auth user, password hoặc khóa.

**Xử lý bất định.** Trong dump này có 0 dòng cần cách ly do tồn kho/lịch sử. Nếu nguồn khác có history không có copy-level provenance, ghi ID và lý do vào holds; giữ đầu sách nhưng hoãn toàn bộ copy của đầu đó để tránh tạo khả dụng sai. Nếu còn holds, không duyệt upload. Dữ liệu vi phạm PK, FK catalog, ID hay số lượng sẽ làm migration dừng. Khôi phục bản có bằng chứng vật lý cần bước reconciliation thủ công, không đoán cuốn. Script không hỗ trợ tự ghép lịch sử trong cấu trúc V1 vốn không có copy_id.

**Kết quả thực chạy.** Chạy converter hai lần ra hai thư mục khác nhau. seed_data.json, seed_v2.sql, migration_manifest.json giống nhau từng byte. SHA-256 JSON public được duyệt về mặt kỹ thuật trong bản giao là `49fab10ba0c58c31666379eb148893561195cf2bfca6be7faf65eb4b93933e2b`. Việc duyệt nội dung để upload là quyết định riêng của chủ dự án. Chạy validator và offline seeder cho ra 94 document, số ghi qua mạng là 0.

**Hành vi importer khi được phép dùng.** Mặc định offline, không khởi tạo Firebase SDK. Apply đối chiếu ID với biến cấu hình phê duyệt độc lập, đối chiếu hash của file, mở database (default), dùng batch create-only. Path tồn tại có payload khác sẽ dừng. Mỗi batch atomic; toàn bộ nhiều batch không phải một transaction. Nếu mất mạng, chạy lại cùng manifest sau khi kiểm tra lỗi. Chỉ xác nhận khi đọc lại đủ mọi path trong manifest và so khớp dữ liệu. Số verified là số path thuộc manifest, không tuyên bố cả database trống hay không có path ngoài manifest. Lệnh SQL seed phục vụ schema mới; chạy lại SQL INSERT trên schema đã nạp sẽ báo duplicate. Tính idempotent nằm ở converter và Firestore seeder.

**Correction 2.1.1.** Seed manifest version đổi thành 2.1.1; các thuộc tính mới của catalog/copy đều NULL. SQL seed ghi các NULL này tường minh. Counts và legacy mappings giữ nguyên. Đối chiếu byte-for-byte ở trên áp dụng giữa hai lần chạy cùng converter 2.1.1, không áp dụng giữa hai phiên bản seed. Validator hiện dành cho seed V1 đã rà soát. Muốn dùng seed JSON 2.1 cũ, tái tạo từ chính dump V1 bằng converter mới. Dữ liệu tham khảo độc lập nằm ở Metadata_Reference.json, không được seeder chấp nhận. Nếu từng nạp vào một emulator, thử với emulator mới. Create-only seeder sẽ báo khác payload thay vì ghi đè 2.1.

**SQL đã có loan.** Với schema V2.1 cũ đã có dữ liệu, thử sql/upgrade_v21_to_v211.sql trên bản sao offline, dừng writer, sao lưu trước khi chạy. Với schema sạch chỉ chạy schema_v2.sql. Upgrade lấy hạn gốc từ issued_on và loan_days của từng ticket. Không dùng due_on đang gia hạn làm hạn gốc, không tính phí hồi tố. Sau upgrade đối chiếu audit RENEW cũ và fine đã thu. V2.1 không lưu cặp before/after cho mọi hoạt động; thời gian audit thật có thể khác ngày demo. Không thể tự khẳng định mọi gia hạn cũ hợp lệ hoặc tính lại nợ lịch sử chỉ từ trạng thái hiện tại. Nếu preflight/DDL lỗi, giữ bản sao làm bằng chứng và khôi phục snapshot trước khi thử lại. MySQL DDL có implicit commits. Upgrade script chưa chạy trên MySQL native.
