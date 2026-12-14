# Phân quyền và kiểm tra tính toàn vẹn

**Biên tin cậy.** Firebase Auth xác minh identity và cấp request.auth.uid. Rules đọc profile trong users/{uid} để quyết định role và active. Trường role, borrowerId, active và uid mapping của account được cấp ngoài client. Người dùng có thể đọc profile của mình lúc sign-in, kể cả khi bị vô hiệu, để app hiển thị lý do dừng. Chỉ member active đọc dữ liệu nghiệp vụ. Mọi path ngoài các match cụ thể đều bị từ chối. Không có quyền xóa tài liệu nghiệp vụ từ app.

|Dữ liệu|Borrower|Staff|Admin|
|---|---|---|---|
|User/profile|Get chính mình; cập nhật hai preferences language, darkMode|Như Borrower|Có thể đọc/list profiles. Cấp quyền/Auth lifecycle qua Console/provisioning|
|Borrower, requests, tickets/items, fines/payments|Chỉ chủ hồ sơ. Query cá nhân phải có điều kiện borrowerId. Submit/cancel request và khởi tạo PENDING payment của mình|Đọc và xử lý nghiệp vụ. Borrower profile chỉ được sửa các trường cho phép.|Quyền Staff|
|Books, authors, categories, settings|Đọc|Đọc|Quản lý bằng operation tương ứng; policy update thành snapshot riêng tại lần checkout sau|
|Copies|Chỉ đọc các document AVAILABLE, hoặc count theo bookId và status AVAILABLE. Query không ràng buộc status sẽ bị từ chối.|Xem toàn kho, bàn giao, trả, mất, báo hỏng/sửa.|Thêm/sửa copy, thanh lý, cấp ISBN/barcode|
|Damage reports|Không cấp quyền đọc log nội bộ; lý do phạt được chụp ở fine.reason|Xem và xử lý|Quyền Staff|
|Audit|Get từng receipt của actor; có thể kiểm tra ID chưa tồn tại cho retry|Tương tự|Đọc toàn bộ, query theo target hoặc actor|
|Identifier claims|Không đọc/ghi|Không đọc/ghi|Create-once có owner khớp book/copy sau commit|

**Quyền theo trường.** Create dùng danh sách field cho phép và bắt buộc. Update tài chính, loan và kho dùng diff().affectedKeys().hasOnly(...), rồi kiểm giá trị trước/sau. Ví dụ trả tiền giữ nguyên fineId, amountVnd, borrowerId, initiatedBy; người xác nhận cần role Staff/Admin và UID khác người khởi tạo. Mỗi fee, waiver hay payment dùng integer VND. Amount không âm hoặc dương tùy trường. Key optional của document mới có schema exact được ghi null tường minh. Sửa nhãn/bookId của copy đã cấp, chuyển loan sang borrower khác, đổi hạn gốc và ghi role từ app đều bị chặn. Author/category đã archive có thể tiếp tục được tham chiếu để bảo toàn lịch sử. Book inactive không checkout mới.

**Hai phía của atomic commit.** Mỗi action phải có receipt chưa tồn tại. Receipt đọc after-state của document đích để kiểm lastOp. Document đích kiểm actor/action/target ở receipt. Mỗi write detail kiểm dữ liệu phía đối diện: ticket chứng minh đủ 1–2 item, item khớp slot/copy, copy đòi một item mới chỉ đích danh mình và trùng bookId. Ticket đã tạo bất biến, không có delete; ticket và checkout receipt dùng chung ID nên không thể tái sử dụng một phiếu. Tương tự, confirm đổi payment và số đã thu của fine theo cùng amount. Đóng item trễ buộc phải có fine cố định, marker và amount được kiểm độc lập phía fine. Cấu trúc này chặn cả trường hợp client cố bỏ một write khỏi batch.

**Thời gian.** Request.time từ server quyết định library day UTC+7. Server timestamp transform cho các At phải bằng request.time trong Rules. Overdue chỉ tạo tại RETURN/RETURN_DAMAGED/LOST khi công thức snapshot > 0. RENEW chỉ cho ACTIVE chưa qua hạn, so beforeDue/afterDue receipt với document thật và cộng đúng renewalDays từ ticket. Lệnh mới không thể xóa fine bằng cách tự đặt ngày trên thiết bị. Clock lệch gần nửa đêm có thể làm lệnh hợp lệ về ý định bị từ chối; đọc lại state và tính theo ngày hiện hành.

**So khớp dữ liệu dẫn xuất.** Số dư mỗi fine là originalVnd − waivedVnd − paidVnd. paidVnd chỉ đổi cùng PENDING → SUCCESS. Số copy khả dụng lấy từ copies.status, dùng count aggregation. availableCount của V2.1.1 giữ để bảo toàn seed; app không dùng nó để chào số lượng hay cho phép checkout. Khi lập issue phải cùng đổi copy; giải quyết lại một RESOLVED issue bị chặn. Mỗi copy dùng lastIssue để buộc chính xác một delta cho mỗi mutation. Một batchId chỉ nhóm lịch sử, không tự mang quyền ghi.

**Giới hạn có chủ đích.** Rules không tự truy vấn toàn collection để đếm hoặc chạy vòng lặp trên giỏ tùy ý. Số slot checkout, đường batch hỗ trợ và access budget tính trong Transaction_Specification.md. Không có API tùy ý ghi ledger/stock. Khác biệt về chi phí sửa, mức hỏng và nội dung lý do vẫn thuộc quyết định có thẩm quyền của nhân viên. Một staff không thể tự confirm intent do chính mình khởi tạo; một Staff/Admin khác phải đăng nhập. Sửa ISBN/barcode đã cấp hoặc đổi UID mapping là thao tác quản trị ngoài demo. Nếu cần công nợ từ snapshot hoàn toàn nhất quán để ra quyết định thanh toán, chỉ chốt trên fine cụ thể và recheck trong transaction. Các query summary nhiều collection ở client có thể đến từ hai thời điểm khác nhau.

**Phạm vi xác minh.** Rules tests dùng client SDK và mock identities để kiểm quyền. Authentication suite dùng Email/Password Auth Emulator thực cho ba lần chuyển account. Bộ fixture privileged chỉ dựng trạng thái đầu. SQL/Python và Admin SDK không thực thi bộ Rules này. Xem kết quả Emulator và phạm vi còn cần kiểm thử trên iOS trong Test_Report.md.

[Firestore Rules](https://firebase.google.com/docs/firestore/security/rules-conditions) · [Rules với query](https://firebase.google.com/docs/firestore/security/rules-query) · [Timestamp](https://firebase.google.com/docs/reference/rules/rules.Timestamp)
