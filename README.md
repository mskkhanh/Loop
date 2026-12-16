# Loop

Loop là ứng dụng nghe nhạc trên thanh menu macOS. Bấm vào nốt nhạc để mở danh sách phát.

- Bấm **+** để thêm một tệp âm thanh. Rê chuột lên bài rồi bấm **×** để bỏ bài khỏi danh sách. Tệp nhạc gốc vẫn nằm trên máy.
- Kéo một bài lên hoặc xuống để đổi thứ tự phát. Loop lưu lại thứ tự mới.
- Bấm vào tên bài để phát. Bấm lại hoặc dùng nút phát ở đầu hộp để tạm dừng hay tiếp tục.
- Khi Loop đang mở, bấm **⌥⌘1** để phát. Bấm lại để tạm dừng, rồi bấm tiếp để nghe từ chỗ đã dừng.
- Bấm biểu tượng chế độ phát để chọn **Phát một lượt**, **Lặp danh sách** hoặc **Lặp từng bài**. Biểu tượng cạnh tên bài cho biết bài đang phát hoặc đang tạm dừng.
- Dark Noise, Bright Noise, Night, Ocean và Rain là năm âm nền được tổng hợp riêng cho Loop. Có thể thêm lại âm nền đã xóa bằng menu **…**.
- Danh sách và chế độ phát được lưu trên máy. Loop phát tệp tại chỗ và không cần kết nối Internet.

## Chụp màn hình

- Bấm **Ctrl + Z** hoặc mở **… → Chụp màn hình**. Lần đầu dùng, cấp quyền ghi màn hình trong Cài đặt macOS.
- Kéo để chọn vùng trên một màn hình, hoặc rê chuột lên cửa sổ rồi bấm để chụp cửa sổ. Kích thước pixel cập nhật trong lúc kéo.
- Sau khi chọn, kéo bên trong để vẽ mũi tên ngay. Rê đến cạnh hoặc góc để thấy con trỏ co giãn đúng hướng, rồi kéo để cắt lại vùng chụp. Giữ **⌘ Command** và kéo bên trong để di chuyển cả khung. Con trỏ bàn tay nắm lại khi kéo. **⌘Z** hoàn tác lần chỉnh khung gần nhất.
- Dùng **1** để vẽ mũi tên cam, **2** để gõ chữ cam và **3** để phủ mosaic bằng ô nhiễu. Ba nút trên thanh công cụ cũng chọn được các chế độ này.
- Kéo chữ hoặc một trong hai đầu mũi tên để đổi vị trí. Bấm **⌘Z** để hoàn tác lần thêm hoặc di chuyển chú thích gần nhất.
- Bấm **Space**, **Enter** hoặc **⌘C** để sao chép ảnh PNG. Bấm **⌘ Enter** hoặc **⌘S** để lưu PNG vào Downloads. Hai nút cuối thanh công cụ cũng thực hiện các thao tác đó. **Esc** đóng chế độ chụp ngay, kể cả khi cửa sổ khác (ví dụ Pomodoro) đang ở phía trước.

## Tiến trình nền

Trong menu **…**, mở **Tiến trình nền** để chặn hoặc cho phép riêng widget Lời nhắc, Ghi chú, Nhật ký, Chứng khoán, Screen Time, Ảnh (Kỷ niệm) và Nhà (Home). Mỗi widget gồm một hoặc hai tiện ích mở rộng (ví dụ Screen Time có widget và phần cấu hình), Loop chặn đủ cả hai. Loop không tắt dịch vụ ghi thời gian sử dụng của Screen Time, chỉ tắt widget. Các mục này mặc định được chặn khi mở Loop. Loop áp dụng lựa chọn cho tài khoản hiện tại và kiểm tra lại trạng thái PlugInKit. macOS có thể giữ một tiến trình widget đã nạp sẵn. Cửa sổ hiển thị điều đó nếu phát hiện được.

Mục **Tự động tắt** có bảy công tắc, mặc định bật. Loop kiểm tra mỗi 15 giây.

- **Tắt Siri (không đụng Spotlight)**: mặc định **tắt**, anh bật khi cần. Bật thì Loop đặt "Hỏi Siri" về tắt trong cài đặt, chặn `com.apple.Siri.agent` bằng `launchctl disable` rồi đóng tiến trình Siri.app nếu nó vẫn xuất hiện. Tắt công tắc để trả lại cài đặt Siri trước đó. Loop **không bao giờ** đụng tới "Siri AI.app" (service `com.apple.campo`): trên macOS 27 chính tiến trình đó chạy cửa sổ Spotlight mà Cmd+Space mở ra, nên đóng hay disable nó làm Cmd+Space không còn hiện cửa sổ nữa (lỗi của bản 1.5.11 đến 1.5.18). Loop không đụng tới SIP, nên macOS vẫn có thể bật lại Siri sau khi cập nhật hệ thống.
- **Tắt Cua Driver khi không ai gọi**: đóng ứng dụng Cua Driver khi không còn lệnh `cua-driver` nào của Claude Code hay ChatGPT kết nối trong 1 phút, hoặc khi có kết nối nhưng Cua Driver không dùng CPU trong 5 phút.
- **Tắt máy ảo Lima khi không dùng 5 phút**: Loop tìm các máy ảo Lima đang chạy (cả Colima) qua tiến trình `limactl hostagent`. Máy ảo bị dừng bằng `limactl stop` (dùng `--force` nếu treo) khi trong 5 phút liền không có dấu hiệu dùng: CPU của máy ảo chỉ ở mức chạy không (dưới khoảng 4%), không có lệnh `docker`, `docker-compose`, `ssh` hay `limactl shell` đang chạy, và `docker ps` không có container nào chạy nền. Dù ai mở máy ảo cũng vậy. Ngoài ra, máy ảo mở khi đang có Claude Code chạy sẽ dừng sau khi Claude Code thoát hết hơn 30 giây; máy ảo đã chạy sẵn trước khi mở Loop không bị dừng theo cách này. Loop không bao giờ chặn máy ảo khởi động, Claude Code hay `colima start` bật lại bình thường.
- **Khởi động lại Control Center khi phình to**: Control Center của macOS 27 rò rỉ bộ nhớ, tăng khoảng 100 MB mỗi ngày. Khi mức bộ nhớ thật (footprint, giống cột Memory của Activity Monitor) vượt 250 MB, Loop gửi SIGTERM cho nó; launchd mở lại ngay, menu bar chớp khoảng 1-2 giây và bộ nhớ về khoảng 30 MB. Cách nhau ít nhất 3 giờ giữa hai lần. Loop không phát hiện được lúc bạn đang mở bảng điều khiển nên có thể đóng nó đúng lúc đó.
- **Tắt tiến trình test bị bỏ quên**: đóng `swiftpm-testing-helper` và `xctest` mà tiến trình cha là launchd (lần chạy test đã mất) và đã chạy hơn 1 giờ. Chúng có thể giữ hàng trăm MB sau một lần `swift test` bị treo. Loop dùng SIGKILL vì tiến trình đó không còn gì để lưu và có thể bỏ qua SIGTERM. Test đang chạy bình thường có tiến trình cha khác nên không bị đụng tới.
- **Tắt Python http.server khi không dùng 5 phút**: đóng tiến trình `python -m http.server` khi 5 phút liền không có kết nối TCP nào đang mở và gần như không dùng CPU. Không chặn, chạy lại lệnh là có lại.
- **Chặn AdGuard chạy nền**: `launchctl disable` rồi `bootout` hai mục đăng nhập của AdGuard (`TC3Q7MAJXF.com.adguard.safari.AdGuard.Helper`, `com.adguard.mac.adguard.loginhelper`) để nó không tự chạy lại sau khi đăng nhập. Không gỡ cài đặt gì. Tắt công tắc thì Loop bật lại hai mục đó (`launchctl enable`).

Siri và Screen Time mở trang Cài đặt macOS tương ứng.

## Pomodoro

Trong menu **…**, mở **Pomodoro…**. Anh cũng có thể bấm chuột trái hay phải vào đồng hồ nổi để mở ngay, hoặc để chuột đứng trên đồng hồ khoảng 0,15 giây. Rê chuột chỉ mở Pomodoro khi panel nhạc đã đóng và không có phiên chụp màn hình. Cửa sổ mở ngay dưới đồng hồ và chuyển lên trên khi thiếu chỗ.

Sau khi chuột đã vào đồng hồ, cửa sổ hoặc khe giữa hai phần, đưa chuột ra ngoài vùng đó để đóng. Cửa sổ giữ mở khi đang nhập liệu, mở khung sự kiện, mở danh sách thời lượng, chọn app hoặc giữ nút chuột để kéo. Bấm lại vào đồng hồ để đóng. Nếu vừa mở bằng cách rê chuột, lần bấm trái trong khoảng 0,6 giây đầu giữ cửa sổ mở. Khi cửa sổ đã đóng, rê chuột ra khỏi đồng hồ rồi quay lại để mở bằng hover.

- Bấm **⌥⌘2** ở bất cứ đâu để bắt đầu, tạm dừng hoặc chạy tiếp. Bấm **Enter** trong ô **Việc đang tập trung** để bắt đầu hoặc chạy tiếp và đóng cửa sổ. Lúc đang đếm, Enter chỉ đóng cửa sổ. Tạm dừng giữ nguyên thời gian còn lại và mở lại các app đang bị chặn. Bấm **⇧⌥⌘2** để dừng hẳn và xóa phiên đang chạy.
- Hết giờ tập trung thì chuyển sang giờ nghỉ rồi tự quay lại tập trung, cho tới khi dừng. Có tiếng báo mỗi lần đổi. Đồng hồ nổi màu đen mặc định hiện số đếm ngược mm:ss bằng chữ trắng ngay dưới notch hoặc thanh menu. Trong tab **Thời lượng**, **Show task** hiện tên task và **Show time** hiện giờ hiện tại. Khi tắt tên task trên đồng hồ, rê chuột lên đồng hồ sẽ hiện tên task cho tới khi cửa sổ mở. Dừng phiên sẽ ẩn đồng hồ.
- Kéo đồng hồ nổi để đặt ở bất cứ đâu, kể cả lên vùng thanh menu; Loop nhớ chỗ đó và đồng hồ vẫn hiện khi thanh menu ẩn. Giữ **⌥ Option** và bấm đúp vào đồng hồ để đưa nó về dưới notch.
- Hai ô **Tập trung** (1–180 phút, mặc định 25) và **Nghỉ** (1–60 phút, mặc định 5) nằm cùng một hàng. Bấm chevron cạnh số phút để chọn nhanh. Ô **Tập trung** có các mốc 5, 10, 15, 20, 25, 30, 45, 60, 90, 120 phút. Ô **Nghỉ** có 5, 10, 15 phút. Anh cũng có thể gõ số rồi bấm Enter. Nếu gõ chữ, ô trở về giá trị cũ. Thời lượng mới áp dụng từ lần đếm kế tiếp.
- Bấm vào ô **Việc đang tập trung** để nhập tên task. Loop nhớ tối đa 80 ký tự. Các ô nhập của cửa sổ và khung sự kiện hỗ trợ **⌘A**, **⌘C**, **⌘V**, **⌘X** và **⌘Z**. Bấm **⌘W** để đóng cửa sổ, hoặc **Esc** khi khung sự kiện đã đóng. Kéo vào nền cửa sổ để dời nó.
- Bấm một ngày trên lịch để mở khung sự kiện cạnh ô ngày. Nhập giờ theo dạng HH:mm, tên và ghi chú nếu cần, rồi bấm **Thêm**. Bấm **×** cạnh một sự kiện để xóa. Nếu có hơn ba sự kiện, cuộn trong khung để xem thêm. Bấm ngày khác để chuyển khung sang ngày đó. Bấm lại ngày đang chọn, bấm ra ngoài, đổi tháng hoặc bấm **Esc** để đóng khung.
- Cửa sổ co giãn theo số tuần của tháng đang xem. Lịch hiện số ngày hôm nay bằng màu cam và tô nền nhẹ cho ngày đang chọn. Ngày có sự kiện được đánh dấu bằng chấm, riêng chấm của hôm nay có màu cam. Đến giờ, Loop phát âm Glass và hiện thông báo nhấp nháy ở vị trí đồng hồ, kể cả khi đồng hồ đang ẩn. Bấm vào thông báo để tắt và xem sự kiện kế tiếp nếu có.
- Ba biểu tượng trên cùng mở các phần **Thời lượng**, **Thống kê** và **App bị chặn**. Rê chuột lên biểu tượng để xem tên.
- **App bị chặn khi tập trung** (biểu tượng hình cấm): Loop không chặn đồng loạt. Chỉ các app trong danh sách mới bị chặn. Bấm **Chọn…** để thêm app từ thư mục Applications, bấm ✕ để bỏ. Khi bắt đầu giờ tập trung, Loop yêu cầu các app đó đang chạy thoát bình thường, nên app còn hỏi lưu tài liệu sẽ chưa đóng hẳn và Loop hỏi lại sau mỗi 3 giây (để không mất tài liệu chưa lưu). Còn app bạn MỞ trong giờ tập trung thì bị buộc tắt ngay bằng tín hiệu SIGKILL (không app nào bỏ qua được) ngay khi nó xuất hiện trong danh sách tiến trình, tức trước cả khi cửa sổ kịp hiện. Loop không có cách chặn hẳn từ trước khi khởi động, vì việc đó cần quyền Endpoint Security của Apple mà app tự ký không có. Giờ nghỉ và lúc tạm dừng mở lại bình thường; app mở lúc tạm dừng sẽ bị tắt khi bấm tiếp tục. Chặn tối đa 8 app. Không chặn được Loop và Finder.
- **Thống kê**: Loop cộng thời gian tập trung theo ngày. Tab này gọn: một hàng bốn số lớn (hôm nay, 7 ngày, 30 ngày, tất cả, ghi nhỏ gọn dạng hh:mm, ví dụ 05:19), bên dưới là biểu đồ cột 7 ngày gần nhất to và rõ (cột hôm nay sáng nhất, trên mỗi cột có số), và một dòng nhỏ đếm số phiên. **Bấm đúp vào đồng hồ nổi** để mở cửa sổ ngay ở tab này (đang mở rồi thì chuyển sang tab này). Dừng hoặc tạm dừng giữa chừng vẫn tính phần thời gian đã tập trung (dưới 5 giây thì không tính). Số phiên chỉ đếm các giờ tập trung đã chạy hết. Dữ liệu chỉ nằm trên máy.
- Bấm **Ctrl + Z** để chụp màn hình khi cửa sổ Pomodoro đang mở thì cửa sổ vẫn ở yên, nên chụp được cả nó.
- Nếu đóng Loop giữa lúc đang đếm, lần mở sau Loop tiếp tục nếu chưa hết giờ.

## Build

Cần macOS 13 trở lên và Xcode Command Line Tools.

```sh
./Tools/build.sh
```

Mở **Loop.app** ở thư mục dự án. Build ký ad-hoc và gắn yêu cầu chữ ký theo mã định danh của từng gói, nên quyền ghi màn hình đã cấp vẫn còn sau khi build lại. Lần đầu sau khi đổi sang cách ký này, hãy xóa Loop Capture khỏi danh sách Ghi màn hình rồi cấp lại. Bản build hỗ trợ cả Apple silicon và Intel. Loop xuất hiện trên thanh menu và ẩn icon Dock.

Các tệp WAV có sẵn trong repo. Để tạo lại âm nền, chạy `python3 Tools/generate-sounds.py`.
