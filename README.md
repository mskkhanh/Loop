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

Trong menu **…**, mở **Pomodoro…** (hoặc bấm chuột phải vào đồng hồ nổi) để hẹn giờ tập trung và chọn app cần chặn.

- Cửa sổ Pomodoro không có đồng hồ lớn và không có nút: giờ đếm ngược nằm ở vùng nổi dưới notch. Bấm **⌥⌘2** ở bất cứ đâu để bắt đầu (hoặc gõ Focus task rồi bấm **Enter**: Pomodoro chạy và cửa sổ tự đóng). Bấm ⌥⌘2 lần nữa để tạm dừng, bấm tiếp để chạy tiếp (Enter chỉ bắt đầu hoặc tiếp tục, không tạm dừng; lúc đang đếm thì Enter chỉ đóng cửa sổ). Tạm dừng giữ nguyên thời gian còn lại và mở lại các app đang bị chặn. Bấm **⇧⌥⌘2** để dừng hẳn và xóa phiên đang chạy.
- Hết giờ tập trung thì chuyển sang giờ nghỉ rồi tự quay lại tập trung, cho tới khi dừng. Có tiếng báo mỗi lần đổi. Khi đang đếm, đồng hồ hiện thành một vùng nổi nhỏ màu đen, nằm cố định ở giữa mép trên màn hình, ngay dưới notch của MacBook (máy không có notch thì nằm dưới thanh menu). Vùng nổi chỉ có thời gian đếm ngược mm:ss, không có biểu tượng hay chữ nào khác: chữ luôn màu trắng ở mọi trạng thái. Rê chuột lên vùng nổi thì hiện ngay một khung nhỏ màu đen bên dưới ghi Focus task đang làm (nếu đã nhập). Bấm chuột phải vào vùng nổi để mở ngay cửa sổ Pomodoro, bấm chuột phải lần nữa để đóng. Bấm chuột trái vào nó không làm gì (vùng nổi chỉ cao 20pt, che rất ít). Hết phiên hoặc dừng thì nó biến mất.
- Thời lượng tập trung (1–180 phút, mặc định 25) và nghỉ (1–60 phút, mặc định 5) là hai ô gõ số được. Bấm nút mũi tên ở cuối ô để chọn nhanh: tập trung có 5, 10, 15, 20, 25, 30, 45, 60, 90, 120 phút, nghỉ có 5, 10, 15 phút. Gõ số khác rồi Enter cũng được; gõ chữ thì ô trở về giá trị cũ. Thời lượng mới áp dụng từ lần đếm kế tiếp.
- Ô **Focus task** nằm ở đầu cửa sổ, dưới hàng icon để ghi việc đang tập trung. Mở cửa sổ là con trỏ nằm sẵn trong ô này, gõ được ngay; nội dung được nhớ lại (tối đa 80 ký tự). Cửa sổ không vẽ khung viền hay đường kẻ quanh các nhóm, để gọn.
- Cửa sổ Pomodoro không có thanh tiêu đề. Bấm **Esc** hoặc **⌘W** để đóng, hoặc bấm chuột phải vào đồng hồ nổi lần nữa. Kéo vào nền cửa sổ để dời nó.
- Ở góc trên bên phải, phía trên ô Focus task có ba biểu tượng nhỏ để đổi phần hiển thị cho cửa sổ gọn: đồng hồ (thời lượng), biểu đồ cột (thống kê) và hình cấm (app bị chặn). Rê chuột lên biểu tượng để xem tên.
- **App bị chặn khi tập trung** (biểu tượng hình cấm): Loop không chặn đồng loạt. Chỉ các app trong danh sách mới bị chặn. Bấm **Chọn…** để thêm app từ thư mục Applications, bấm ✕ để bỏ. Khi bắt đầu giờ tập trung, Loop yêu cầu các app đó đang chạy thoát bình thường, nên app còn hỏi lưu tài liệu sẽ chưa đóng hẳn và Loop hỏi lại sau mỗi 3 giây (để không mất tài liệu chưa lưu). Còn app bạn MỞ trong giờ tập trung thì bị buộc tắt ngay bằng tín hiệu SIGKILL (không app nào bỏ qua được) ngay khi nó xuất hiện trong danh sách tiến trình, tức trước cả khi cửa sổ kịp hiện. Loop không có cách chặn hẳn từ trước khi khởi động, vì việc đó cần quyền Endpoint Security của Apple mà app tự ký không có. Giờ nghỉ và lúc tạm dừng mở lại bình thường; app mở lúc tạm dừng sẽ bị tắt khi bấm tiếp tục. Chặn tối đa 8 app. Không chặn được Loop và Finder.
- **Thống kê**: Loop cộng thời gian tập trung theo ngày và hiện hôm nay, 7 ngày, 30 ngày, tổng cộng cùng biểu đồ cột 7 ngày gần nhất. Dừng hoặc tạm dừng giữa chừng vẫn tính phần thời gian đã tập trung (dưới 5 giây thì không tính). Số phiên chỉ đếm các giờ tập trung đã chạy hết. Dữ liệu chỉ nằm trên máy.
- Bấm **Ctrl + Z** để chụp màn hình khi cửa sổ Pomodoro đang mở thì cửa sổ vẫn ở yên, nên chụp được cả nó.
- Nếu đóng Loop giữa lúc đang đếm, lần mở sau Loop tiếp tục nếu chưa hết giờ.

## Bảng emoji (gõ dấu hai chấm)

Ở bất kỳ app nào, gõ **:** (đầu từ, sau khoảng trắng hoặc đầu dòng) thì hiện một bảng nền đen gần con trỏ với các emoji hay dùng. Gõ tiếp từ khóa thì bảng lọc ngay.

- Gõ tiếng Việt có dấu hoặc không dấu đều được: `:sao`, `:cười`, `:cuoi`, `:tim`. Từ khóa tiếng Anh (`:star`, `:smile`) cũng được, xếp sau tiếng Việt.
- Mũi tên **← → ↑ ↓** để chọn, **Enter** để thay `:từ khóa` bằng emoji, **Esc** để đóng. Bấm chuột vào một emoji cũng được. Gõ khoảng trắng, dấu câu hay xóa hết đến dấu `:` thì bảng tự đóng và Loop không chèn gì.
- Mới gõ `:` thì bảng hiện các emoji dùng gần nhất, sau đó là bộ mặc định (⭐ ✅ 📌 ✍️ ✏️ 😀 …).
- Chỉ có khoảng 500 emoji phổ biến nhất (danh sách ở `Tools/common-emoji.txt`, sau khi sửa chạy `python3 Tools/generate-emoji.py <thư mục dữ liệu>` như ghi trong tệp đó). Dữ liệu tên và từ khóa tiếng Việt lấy từ CLDR.
- Không bật khi dấu `:` đứng ngay sau chữ ("Lưu ý:", "https:"), nên không làm phiền khi gõ văn bản.
- Cần quyền **Trợ năng** (và **Giám sát đầu vào**) cho Loop trong Cài đặt macOS → Quyền riêng tư & Bảo mật. Lần đầu mở, macOS sẽ hỏi. Cấp xong là bảng chạy ngay, không cần mở lại Loop. Menu **…** có mục **Bảng emoji khi gõ :** để bật hoặc tắt (mặc định bật; dòng ghi "chờ quyền Trợ năng" nghĩa là macOS chưa cấp).
- Tương thích OpenKey và các bộ gõ tiếng Việt khác: Loop đọc phím sau khi bộ gõ đã xử lý, nên thấy đúng chữ có dấu bộ gõ tạo ra. Khi chèn, Loop xóa `:từ khóa` bằng phím xóa rồi gõ emoji, các phím này không đi qua bộ gõ.
- Bảng nhỏ, hiện ngay sát dòng đang gõ: dòng ở nửa dưới màn hình thì bảng nằm phía trên, dòng ở nửa trên thì bảng nằm phía dưới, nên không che chữ đang gõ. Loop không bật trong app có bảng `:` riêng (Note, bundle id `com.mskkhanh.note`, danh sách `AppsWithOwnPicker` trong `LoopEmoji.m`).
- Vị trí bảng lấy từ con trỏ chữ qua Trợ năng. App nào không cho biết vị trí (một số app Chrome/Electron) thì bảng hiện cạnh con trỏ chuột.

## Build

Cần macOS 13 trở lên và Xcode Command Line Tools.

```sh
./Tools/build.sh
```

Mở **Loop.app** ở thư mục dự án. Build ký ad-hoc và gắn yêu cầu chữ ký theo mã định danh của từng gói, nên quyền ghi màn hình đã cấp vẫn còn sau khi build lại. Lần đầu sau khi đổi sang cách ký này, hãy xóa Loop Capture khỏi danh sách Ghi màn hình rồi cấp lại. Bản build hỗ trợ cả Apple silicon và Intel. Loop xuất hiện trên thanh menu và ẩn icon Dock.

Các tệp WAV có sẵn trong repo. Để tạo lại âm nền, chạy `python3 Tools/generate-sounds.py`.
