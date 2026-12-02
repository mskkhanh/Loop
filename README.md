# Loop

Loop là ứng dụng nghe nhạc trên thanh menu macOS. Bấm vào nốt nhạc để mở danh sách phát.

- Bấm **+** để thêm một tệp âm thanh. Rê chuột lên bài rồi bấm **×** để bỏ bài khỏi danh sách. Tệp nhạc gốc vẫn nằm trên máy.
- Kéo một bài lên hoặc xuống để đổi thứ tự phát. Loop lưu lại thứ tự mới.
- Bấm vào tên bài để phát. Bấm lại hoặc dùng nút phát ở đầu hộp để tạm dừng hay tiếp tục.
- Chọn **Phát một lượt**, **Lặp danh sách** hoặc **Lặp từng bài**. Biểu tượng cạnh tên bài cho biết bài đang phát hoặc đang tạm dừng.
- Dark Noise, Bright Noise, Night, Ocean và Rain là năm âm nền được tổng hợp riêng cho Loop. Có thể thêm lại âm nền đã xóa bằng menu **…**.
- Danh sách và chế độ phát được lưu trên máy. Loop phát tệp tại chỗ và không cần kết nối Internet.

## Build

Cần macOS 13 trở lên và Xcode Command Line Tools.

```sh
./Tools/build.sh
```

Mở **Loop.app** ở thư mục dự án. Bản build hỗ trợ cả Apple silicon và Intel. Loop xuất hiện trên thanh menu và ẩn icon Dock.

Các tệp WAV có sẵn trong repo. Để tạo lại âm nền, chạy `python3 Tools/generate-sounds.py`.
