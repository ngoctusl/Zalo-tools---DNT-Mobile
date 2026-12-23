## v2.5.55
- Sửa lỗi biên dịch tại phần đẩy thông báo Công việc & Lịch hẹn (dùng đúng trường mô tả của lịch hẹn và truyền đúng tham số kiểm tra trạng thái tắt thông báo), giữ nguyên toàn bộ nâng cấp thông báo nổi có 3 nút thao tác nhanh và giao diện chuẩn HyperOS của v2.5.54.

## v2.5.54
- Đẩy thông báo nổi trực tiếp lên thanh thông báo điện thoại ngay khi phát hiện Công việc hoặc Lịch hẹn mới (kênh ưu tiên cao) kèm sẵn 3 nút thao tác nhanh Hoàn thành, Hủy và Tắt thông báo ngay ngoài màn hình.
- Làm lại giao diện thông báo đẩy (cả thông báo việc/hẹn lẫn thông báo cập nhật) theo phong cách chuẩn HyperOS/Android: bỏ khung tùy chỉnh thô, không lặp đôi logo ứng dụng, tiêu đề sạch không rác emoji, hiển thị gọn gàng nội dung điểm mới và hàng nút bấm dạng viên thuốc sắc nét.

## v2.5.53
- Thiết kế lại hoàn toàn giao diện thông báo đẩy khi tải xong bản cập nhật: dùng biểu tượng tải xong sắc nét chuẩn Android kèm màu nhấn xanh đặc trưng, hiển thị biểu tượng ứng dụng cỡ lớn bên phải, tiêu đề gọn sạch không rác emoji, kèm dung lượng gói cài đặt, tóm tắt điểm mới trực tiếp trong khung mở rộng và nút Cài đặt ngay.

## v2.5.52
- Nâng cấp cơ chế tự động kiểm tra và tải ngầm phiên bản mới: lưu gói cài đặt vào bộ nhớ bền vững của ứng dụng (không bị hệ điều hành tự dọn như thư mục cache), rút ngắn chu kỳ tự kiểm tra còn 90 giây khi mở lại app và 3 phút khi đang dùng (dùng ETag nên không tốn hạn mức), thêm giới hạn chờ 45 giây kèm tự thử lại nếu mạng chập chờn.
- Hiển thị thanh trạng thái tự động tải và nút Chạm để cài đặt ngay ở mọi tab khi có bản mới, đồng thời bật hộp thoại cài đặt ngay sau khi tải xong thay vì ẩn im lặng.

## v2.5.51
- Sửa lỗi biên dịch tại bộ chấm điểm đối chiếu vị trí tài liệu (thay thuộc tính không tồn tại bằng ghi chú vai trò và hồ sơ giao tiếp của nhóm theo dõi), giữ nguyên toàn bộ nâng cấp dọn trùng tài liệu và mặc định thu gọn 3 tab của v2.5.50.

## v2.5.50
- Sửa triệt để lỗi báo sai "đúng nhóm" khi kiểm tra lại vị trí tài liệu: loại bỏ việc tự đối chiếu vòng tròn với lịch sử máy khi Zalo Web đang tạm ngắt; luôn phát hiện và dọn sạch bản trùng chéo nhiều nhóm (trong vòng 7 ngày hoặc cùng người gửi) bằng chấm điểm lịch sử nhắn tin, từ khóa nhóm và mốc thời gian gốc, đồng thời dọn sạch tệp đính kèm bị gán nhầm trong lịch sử tin nhắn và thêm nút Mở Zalo Web ngay trong hộp thoại kết quả để đối chiếu trực tiếp.
- Toàn bộ 3 tab Phân tích (Tài liệu & Tin), Theo dõi, và Việc & Hẹn (Công việc & Lịch hẹn) luôn mặc định ở trạng thái thu gọn và tự thu gọn lại mỗi khi chuyển tab, giúp giao diện gọn gàng để người dùng tự mở đúng nhóm cần xem, kèm nút Mở rộng/Thu gọn tất cả trên thanh tiêu đề.
- Rà soát và nâng cấp thêm: khi bấm Đổi nhóm hoặc Xóa tài liệu thủ công cũng tự dọn sạch đính kèm cũ ở nhóm sai trong lịch sử tin nhắn, và sửa lỗi cắt ký tự đầu với tên nhóm có biểu tượng cảm xúc (emoji).

## v2.5.49
- Sửa lỗi bấm nút Kiểm tra lại vị trí (và Kiểm tra lại trên từng tài liệu) bị treo ngầm hoặc không hiện kết quả: thêm giới hạn thời gian cho lệnh kiểm tra Zalo Web, tự xóa thông báo cũ bị kẹt và bật hộp thoại kết quả kiểm tra rõ ràng ngay sau khi chạy xong.
- Nâng cấp toàn bộ thông báo nổi (đặc biệt là thông báo Hoàn tác khi hủy/hoàn thành công việc, lịch hẹn) cho phép vuốt sang trái, sang phải, xuống hoặc lên đều tắt được ngay thay vì bắt buộc vuốt xuống, kèm tự đóng an toàn sau 6 giây tránh kẹt màn hình.

Cập nhật v2.5.48:
- Khóa chặt vai vế xưng hô đúng chiều (đọc quy tắc thành viên, hồ sơ vai trò và cách đối phương tự xưng) để AI không bao giờ đảo ngược vai vế như gọi cô/chú thành "cháu", đồng thời bỏ thói quen lặp từ mở đầu "Thì...".
- Nâng cấp đọc sâu nội dung bên trong file tài liệu (trích xuất trực tiếp nội dung file và Bộ não các nhóm nguồn kèm ngữ cảnh 4 tin gần nhất) để khi đối phương hỏi "cụ thể hơn / như nào / chi tiết", AI trả lời đúng con số, điều khoản, mốc ngày giờ thay vì nói chung chung.
- Siết chặt bộ lọc đính kèm file (chỉ gửi file thực sự khớp nội dung) và bổ sung chia sẻ nhanh trực tiếp sang app Zalo Android (nút "Gửi Zalo" trên thẻ tài liệu + thông báo 1 chạm gửi qua app Zalo khi chưa đăng nhập Zalo Web).
- Nâng cấp nút "Kiểm tra lại vị trí" tự động phát hiện và dọn các bản file bị nhân bản sang nhiều nhóm trong cùng khung giờ (kể cả khi không mở Zalo Web), kèm nút "Đổi nhóm" và "Xóa" ngay trên từng thẻ tài liệu.
