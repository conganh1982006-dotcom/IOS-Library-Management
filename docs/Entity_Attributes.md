# Entity attributes · 16 entities

Tên và kiểu dưới đây trùng với SQL. NULL nghĩa là có thể chưa có giá trị. Các khóa ghép và quy tắc theo trạng thái được liệt kê trong Relationship_Specification.md và DDL. BIGINT cho VND là số nguyên. Active mặc định 1, waived_vnd/renewals mặc định 0. Timestamp tạo bản ghi mặc định theo máy chủ.

## users

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|uid|VARCHAR(128)|Không|Firebase Auth UID, giữ nguyên hoa/thường|
|role|VARCHAR(12)|Không|BORROWER / STAFF / ADMIN|
|display_name|VARCHAR(255)|Không|Tên hiển thị|
|active|SMALLINT|Không|1 hoạt động, 0 lưu trữ/vô hiệu|

## borrowers

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|uid|VARCHAR(128)|Có|Firebase Auth UID, giữ nguyên hoa/thường|
|display_name|VARCHAR(255)|Không|Tên hiển thị|
|email|VARCHAR(254)|Có|Địa chỉ liên hệ nếu được phép lưu|
|phone|VARCHAR(32)|Có|Số liên hệ dạng chuỗi, giữ số 0 đầu|
|active|SMALLINT|Không|1 hoạt động, 0 lưu trữ/vô hiệu|

## authors

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|name|VARCHAR(255)|Không|Tên trong danh mục|
|birth_year|INT|Có|Năm sinh từ nguồn đã xác minh|
|biography|TEXT|Có|Tiểu sử tác giả|
|active|SMALLINT|Không|1 hoạt động, 0 lưu trữ/vô hiệu|
|nationality|VARCHAR(100)|Có|Quốc tịch từ nguồn đã xác minh|
|portrait_url|TEXT|Có|URL chân dung tác giả|


## categories

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|name|VARCHAR(255)|Không|Tên trong danh mục|
|active|SMALLINT|Không|1 hoạt động, 0 lưu trữ/vô hiệu|

## books

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|title|VARCHAR(255)|Không|Tên ấn bản|
|category_id|VARCHAR(64)|Có|Thể loại của ấn bản|
|isbn|VARCHAR(17)|Có|ISBN của ấn bản khi xác minh|
|page_count|INT|Có|Số trang dương|
|synopsis|TEXT|Có|Tóm tắt nội dung|
|cover_url|TEXT|Có|Đường dẫn ảnh bìa|
|publisher|VARCHAR(255)|Có|Nhà xuất bản|
|language_code|VARCHAR(35)|Có|Mã ngôn ngữ|
|active|SMALLINT|Không|1 hoạt động, 0 lưu trữ/vô hiệu|
|publication_year|INT|Có|Năm của đúng ấn bản, 1–9999|
|edition|VARCHAR(160)|Có|Tên/số lần xuất bản của ấn bản|


## book_authors

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|book_id|VARCHAR(64)|Không|Đầu sách tham chiếu|
|author_id|VARCHAR(64)|Không|Tác giả tham chiếu|

## book_copies

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(96)|Không|Mã định danh ổn định của bản ghi|
|book_id|VARCHAR(64)|Không|Đầu sách tham chiếu|
|status|VARCHAR(16)|Không|Trạng thái nghiệp vụ của bản ghi|
|condition_grade|VARCHAR(6)|Có|Chất lượng vật lý, NULL khi chưa kiểm kê|
|shelf_location|VARCHAR(120)|Có|Vị trí kệ của riêng cuốn|
|barcode|VARCHAR(128) UNIQUE|Có|Mã vạch dạng chuỗi, giữ số 0 đầu, khác Copy ID|


## library_settings

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|loan_days|INT|Không|Số ngày mượn ban đầu|
|renewal_days|INT|Không|Số ngày cộng mỗi lần gia hạn|
|tier_days|INT|Không|Số ngày tính theo bậc 1|
|rate_first|BIGINT|Không|Đơn giá bậc 1, VND/ngày|
|rate_next|BIGINT|Không|Đơn giá bậc 2, VND/ngày|
|updated_by|VARCHAR(128)|Có|UID Admin đã sửa chính sách|

## borrow_requests

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|borrower_id|VARCHAR(64)|Không|Hồ sơ người mượn chịu trách nhiệm|
|created_by|VARCHAR(128)|Không|UID tạo yêu cầu|
|handled_by|VARCHAR(128)|Có|UID nhân viên xử lý yêu cầu|
|status|VARCHAR(12)|Không|Trạng thái nghiệp vụ của bản ghi|
|created_at|TIMESTAMP|Không|Thời điểm ghi thực tế|
|rejection_reason|VARCHAR(500)|Có|Lý do chỉ khi REJECTED|
|handled_at|TIMESTAMP|Có|Mốc duyệt/từ chối gần nhất của Staff|


## borrow_request_items

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|request_id|VARCHAR(64)|Không|Yêu cầu mượn liên quan|
|book_id|VARCHAR(64)|Không|Đầu sách tham chiếu|
|quantity|INT|Không|Số cuốn được yêu cầu theo đầu sách|

## loan_tickets

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|request_id|VARCHAR(64)|Có|Yêu cầu mượn liên quan|
|borrower_id|VARCHAR(64)|Không|Hồ sơ người mượn chịu trách nhiệm|
|issued_by|VARCHAR(128)|Không|UID nhân viên bàn giao|
|issued_on|DATE|Không|Ngày bàn giao theo lịch thư viện|
|loan_days|INT|Không|Số ngày mượn ban đầu · snapshot|
|renewal_days|INT|Không|Số ngày cộng mỗi lần gia hạn · snapshot|
|tier_days|INT|Không|Số ngày tính theo bậc 1 · snapshot|
|rate_first|BIGINT|Không|Đơn giá bậc 1, VND/ngày · snapshot|
|rate_next|BIGINT|Không|Đơn giá bậc 2, VND/ngày · snapshot|
|created_at|TIMESTAMP|Không|Thời điểm ghi thực tế|

## loan_items

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|ticket_id|VARCHAR(64)|Không|Header của lượt bàn giao|
|copy_id|VARCHAR(96)|Không|Cuốn vật lý cụ thể|
|due_on|DATE|Không|Hạn trả riêng của cuốn|
|state|VARCHAR(12)|Không|Trạng thái dòng chi tiết|
|returned_on|DATE|Có|Ngày đóng item do trả hoặc xác nhận mất|
|closed_by|VARCHAR(128)|Có|UID nhân viên nhận trả/xác nhận mất|
|renewals|INT|Không|Số lần đã gia hạn riêng item|
|active_copy|VARCHAR(96)|Có|Khóa sinh tự động bằng copy_id cho ACTIVE, còn lại NULL|
|original_due_date|DATE|Không|Hạn khi bàn giao, giữ nguyên suốt đời item|


## damage_reports

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|batch_id|VARCHAR(64)|Không|Nhóm các issue nhập trong một lần|
|copy_id|VARCHAR(96)|Không|Cuốn vật lý cụ thể|
|loan_item_id|VARCHAR(64)|Có|Loan item phát sinh nghĩa vụ hoặc liên quan đến issue|
|reason|VARCHAR(500)|Không|Lý do bằng văn bản|
|state|VARCHAR(12)|Không|Trạng thái dòng chi tiết|
|reported_by|VARCHAR(128)|Không|UID người ghi nhận issue|
|reported_at|TIMESTAMP|Không|Thời điểm ghi issue|
|resolved_by|VARCHAR(128)|Có|UID người xử lý cuối|
|resolved_at|TIMESTAMP|Có|Thời điểm đóng issue|
|resolution|VARCHAR(500)|Có|Sửa chữa/xử lý thực tế|
|damage_type|VARCHAR(80)|Có|Loại hư hỏng, thí dụ hỏng gáy|
|severity|VARCHAR(40)|Có|Mức độ mô tả, chưa có taxonomy bắt buộc|
|repair_cost|BIGINT|Có|Chi phí sửa thực tế của issue, VND ≥ 0, NULL khi chưa biết|


## fines

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|loan_item_id|VARCHAR(64)|Không|Loan item phát sinh nghĩa vụ hoặc liên quan đến issue|
|damage_report_id|VARCHAR(64)|Có|Issue liên quan đến khoản phạt hỏng|
|kind|VARCHAR(12)|Không|OVERDUE / DAMAGE / LOST_BOOK|
|reason|VARCHAR(500)|Không|Lý do bằng văn bản|
|original_vnd|BIGINT|Không|Số tiền phạt khi phát sinh, VND|
|waived_vnd|BIGINT|Không|Tổng VND đã miễn giảm|
|assessed_at|TIMESTAMP|Không|Thời điểm lập khoản phạt|
|overdue_item|VARCHAR(64) generated UNIQUE|Có|Khóa kỹ thuật duy nhất mỗi item với fine OVERDUE|


## fine_payments

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi · idempotency key|
|fine_id|VARCHAR(64)|Không|Khoản phạt được thanh toán|
|amount_vnd|BIGINT|Không|Số VND của giao dịch|
|mode|VARCHAR(12)|Không|SIMULATED trong V2.1|
|state|VARCHAR(12)|Không|Trạng thái dòng chi tiết|
|initiated_by|VARCHAR(128)|Không|UID khởi tạo thanh toán|
|confirmed_by|VARCHAR(128)|Có|UID nhân viên xác nhận|
|created_at|TIMESTAMP|Không|Thời điểm ghi thực tế|
|confirmed_at|TIMESTAMP|Có|Thời điểm xác nhận thành công|

## audit_logs

|Thuộc tính|Kiểu SQL|Cho phép NULL|Ý nghĩa|
|---|---|---|---|
|id|VARCHAR(64)|Không|Mã định danh ổn định của bản ghi|
|actor_uid|VARCHAR(128)|Không|UID thực hiện thao tác|
|action|VARCHAR(48)|Không|Loại sự kiện nghiệp vụ|
|target_id|VARCHAR(128)|Không|Mã đối tượng chịu tác động|
|detail|TEXT|Có|Chi tiết/lý do hoặc kết quả lệnh cho audit|
|created_at|TIMESTAMP|Không|Thời điểm ghi thực tế|
