# Relationship specification · tài liệu vẽ ERD

Đọc mỗi dòng từ trái sang phải. “Con/cha” là số dòng con của một cha. “Cha/con” là số cha đối với một dòng con. PK/FK dùng đúng tên trong DDL. Mọi quan hệ lịch sử dùng RESTRICT/NO ACTION mặc định. Archive danh mục và inactive tài khoản qua service.

|Cha · PK|Con · PK|FK tại con → khóa cha|Con/cha|Cha/con|
|---|---|---|---|---|
|users.uid|borrowers.id|uid → uid, UNIQUE|0..1|0..1|
|categories.id|books.id|category_id → id|0..N|0..1|
|books.id|book_authors.(book_id,author_id)|book_id → id|0..N|1|
|authors.id|book_authors.(book_id,author_id)|author_id → id|0..N|1|
|books.id|book_copies.id|book_id → id|0..N|1|
|borrowers.id|borrow_requests.id|borrower_id → id|0..N|1|
|users.uid|borrow_requests.id|created_by → uid|0..N|1|
|users.uid|borrow_requests.id|handled_by → uid|0..N|0..1|
|borrow_requests.id|borrow_request_items.(request_id,book_id)|request_id → id|1..N sau submit|1|
|books.id|borrow_request_items.(request_id,book_id)|book_id → id|0..N|1|
|borrow_requests.id|loan_tickets.id|(request_id,borrower_id) → (id,borrower_id), request_id UNIQUE|0..1|0..1|
|borrowers.id|loan_tickets.id|borrower_id → id|0..N|1|
|users.uid|loan_tickets.id|issued_by → uid|0..N|1|
|loan_tickets.id|loan_items.id|ticket_id → id|1..N sau checkout|1|
|book_copies.id|loan_items.id|copy_id → id|0..N trong lịch sử, 0..1 ACTIVE|1|
|users.uid|loan_items.id|closed_by → uid|0..N|0..1|
|book_copies.id|damage_reports.id|copy_id → id|0..N|1|
|loan_items.id|damage_reports.id|(loan_item_id,copy_id) → (id,copy_id)|0..N|0..1|
|users.uid|damage_reports.id|reported_by → uid|0..N|1|
|users.uid|damage_reports.id|resolved_by → uid|0..N|0..1|
|loan_items.id|fines.id|loan_item_id → id|0..N|1|
|damage_reports.id|fines.id|(damage_report_id,loan_item_id) → (id,loan_item_id)|0..N|0..1|
|fines.id|fine_payments.id|fine_id → id|0..N|1|
|users.uid|fine_payments.id|initiated_by → uid|0..N|1|
|users.uid|fine_payments.id|confirmed_by → uid|0..N|0..1|
|users.uid|library_settings.id|updated_by → uid|0..N|0..1, NULL chỉ lúc bootstrap|
|users.uid|audit_logs.id|actor_uid → uid|0..N|1|

Books ↔ Authors là M:N qua BookAuthors. Hai PK ghép trên bảng nối/request item ngăn lặp cùng cặp. LoanItems có UNIQUE(ticket_id,copy_id) và UNIQUE(active_copy), khóa thứ hai chỉ có giá trị khi ACTIVE. books.isbn, borrowers.email đều UNIQUE khi có giá trị. Các UNIQUE(id,borrower_id), UNIQUE(id,copy_id), UNIQUE(id,loan_item_id) là khóa đích của FK ghép. Các quan hệ 1..N bắt buộc detail lúc commit được bảo vệ bởi service. Một row riêng trong SQL chưa thể đảm bảo cận dưới cho header. target_id của AuditLogs là tham chiếu nghiệp vụ đa loại nên không vẽ FK từ đó tới mọi entity.

Hiệu chỉnh 01.1 giữ nguyên các đường nối ERD. Barcode là alternate key nullable trên BookCopies. Fines có tối đa một dòng OVERDUE cho mỗi LoanItem, được bảo vệ bởi UNIQUE(overdue_item); quan hệ với tất cả loại fine vẫn là 0..N.
