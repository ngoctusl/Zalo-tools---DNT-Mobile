Phiên bản 2.5.68:
- Tối ưu mạnh tốc độ đóng gói GitHub Actions: tách sẵn toàn bộ mã Android Kotlin, XML, biểu tượng, khóa ký số và cấu hình Gradle vào thư mục android/, cache khung Gradle theo phiên bản Flutter để bỏ qua bước tạo lại dự án.
- Tắt R8 minify/shrinkResources và Android Lint khi đóng gói Release, bật Gradle Daemon, UseParallelGC, vfs.watch=false và Kotlin in-process để rút ngắn đáng kể thời gian build mà vẫn giữ nguyên 100% tính năng và chữ ký cập nhật đè.
