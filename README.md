# Zalo Watch AI (Android & iOS)

Ứng dụng di động đọc, theo dõi và phân tích tin nhắn + file đính kèm trên **Zalo Web** bằng **AI API** (Google Gemini hoặc OpenAI-compatible), hỗ trợ tổng hợp công việc và tùy chọn trả lời tự động theo từng nhóm/người dùng.

## Tính năng chính
1. **Tab Zalo Web**: Nhúng trực tiếp `chat.zalo.me` với chế độ giả lập Desktop UA ổn định trên điện thoại, hỗ trợ quét hội thoại và tin nhắn theo thời gian thực.
2. **Tab Theo dõi & Tự động trả lời**: Chọn 1 hoặc nhiều nhóm/người dùng cần theo dõi; bật/tắt **Tự động trả lời (Auto-Reply)** độc lập cho từng nhóm kèm hướng dẫn ngữ cảnh riêng và cơ chế chống lặp tin nhắn (cooldown).
3. **Tab Tổng hợp công việc**: AI tự động đọc hiểu hội thoại, trích xuất đầu việc (Tiêu đề, Nhóm nguồn, Người liên quan, Hạn chót, Mức độ ưu tiên), cho phép lọc và đánh dấu hoàn thành.
4. **Tab Phân tích File & Tin nhắn**: Tự động giải mã và phân tích các file gửi trong nhóm (`.docx`, `.xlsx`, `.pdf`, `.txt`, `.csv`, hình ảnh) qua AI API; hỗ trợ chọn file trực tiếp từ máy để phân tích thử.
5. **Tab Cài đặt API**: Hỗ trợ **Google Gemini API** (khuyên dùng `gemini-3.5-flash-lite` vì đọc trực tiếp được PDF và ảnh), **OpenAI**, hoặc **Custom Endpoint**.

## Cách đưa lên GitHub để build APK (Android) và IPA (iOS)
1. Giải nén file `.zip` và đẩy toàn bộ thư mục lên repository GitHub của bạn (`main` hoặc `master`).
2. Vào tab **Actions** trên GitHub → chọn workflow **Build Android APK & iOS IPA** → bấm **Run workflow** (hoặc tự động chạy khi push).
3. Sau khi build xong (~4–6 phút), tải file ở mục **Artifacts**:
   - `ZaloWatchAI-Android-APK`: Cài trực tiếp lên điện thoại Android.
   - `ZaloWatchAI-iOS-IPA`: File `.ipa` chưa ký (dùng Sideloadly / AltStore / TrollStore hoặc ký bằng Apple Developer Certificate để cài lên iPhone).
