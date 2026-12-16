# Loop

Loop chạy nền trên macOS, không có biểu tượng trên thanh menu hay Dock. Khi Loop đang chạy, mở lại **Loop.app** từ Finder hoặc Spotlight để hiện cửa sổ Pomodoro. Bấm nút **Nhạc** trong cửa sổ để mở danh sách phát. Để thoát Loop, bấm **⌘Q** khi cửa sổ Pomodoro hoặc panel nhạc đang nhận bàn phím, hoặc chọn **Cài đặt → Chung → Thoát Loop**.

- Bấm **+ Thêm nhạc** ở cuối panel để chọn một tệp âm thanh. Dòng này luôn hiện khi cuộn danh sách. Rê chuột lên bài rồi bấm **×** để bỏ bài khỏi danh sách. Tệp nhạc gốc vẫn nằm trên máy.
- Kéo một bài lên hoặc xuống để đổi thứ tự trong danh sách. Loop lưu lại thứ tự mới.
- Bấm một bài để phát lặp. Bấm lại bài đang phát để tạm dừng, rồi bấm tiếp để nghe từ chỗ đã dừng. Bấm bài khác để chuyển bài.
- Khi Loop đang mở, bấm **⌥⌘1** để phát. Bấm lại để tạm dừng, rồi bấm tiếp để nghe từ chỗ đã dừng.
- Biểu tượng cạnh tên bài cho biết bài đang phát hoặc đang tạm dừng.
- Dark Noise, Bright Noise, Night, Ocean và Rain là năm âm nền được tổng hợp riêng cho Loop. Chọn **Cài đặt → Chung → Khôi phục âm nền có sẵn** để thêm lại âm nền đã xóa.
- Danh sách được lưu trên máy. Loop phát tệp tại chỗ và không cần kết nối Internet.

## Chụp màn hình

- Dùng **Ctrl + Z** để chụp màn hình. Nếu Loop không đăng ký được phím tắt, bấm dòng **Chụp màn hình** trong **Pomodoro → Cài đặt → Chung**. Lần đầu dùng, cấp quyền ghi màn hình trong Cài đặt macOS.
- Để sao chép cửa sổ, rê chuột lên cửa sổ rồi bấm **⌘C**. Muốn vẽ lên cửa sổ đang được khoanh, bấm **1** (mũi tên), **2** (chữ) hoặc **3** (mosaic).
- Để chọn vùng trên một màn hình, bấm góc đầu, rê chuột đến góc đối diện rồi bấm lần nữa. Kéo chuột cũng tạo được vùng chọn. Kích thước pixel cập nhật theo khung xem trước.
- Sau khi chọn vùng, kéo cạnh hoặc góc để cắt lại vùng chụp. Giữ **⌘ Command** và kéo bên trong để di chuyển cả khung. Con trỏ bàn tay nắm lại khi kéo. **⌘Z** hoàn tác lần chỉnh khung gần nhất.
- Loop tự chọn công cụ mũi tên (**1**) khi chốt vùng. Kéo bên trong vùng để vẽ mũi tên cam. Bấm **2** để gõ chữ cam hoặc **3** để phủ mosaic bằng ô nhiễu. Cả ba công cụ đều có biểu tượng trên thanh công cụ.
- Kéo chữ hoặc một trong hai đầu mũi tên để đổi vị trí. Bấm **⌘Z** để hoàn tác lần thêm hoặc di chuyển chú thích gần nhất.
- Sau khi chọn vùng, bấm **Space**, **Enter** hoặc **⌘C** để sao chép ảnh PNG. Bấm **⌘ Enter** hoặc **⌘S** để lưu PNG vào Downloads. Hai nút cuối thanh công cụ cũng thực hiện các thao tác đó. **Esc** đóng chế độ chụp ngay, kể cả khi cửa sổ khác (ví dụ Pomodoro) đang ở phía trước.

## Tiến trình nền

Mở **Pomodoro → Cài đặt → Tiến trình nền** rồi bấm thẻ **Lời nhắc**, **Ghi chú**, **Nhật ký**, **Chứng khoán**, **Screen Time**, **Ảnh** hoặc **Nhà** để bật hoặc tắt chặn widget. Thẻ có viền cam khi đang chặn. Cuộn trong tab để xem hết các mục khi màn hình thiếu chỗ. Mỗi widget gồm một hoặc hai tiện ích mở rộng (ví dụ Screen Time có widget và phần cấu hình), Loop chặn đủ cả hai. Loop không tắt dịch vụ ghi thời gian sử dụng của Screen Time, chỉ tắt widget. Các mục này mặc định được chặn khi mở Loop. Loop áp dụng lựa chọn cho tài khoản hiện tại và kiểm tra lại trạng thái PlugInKit. macOS có thể giữ một tiến trình widget đã nạp sẵn. Rê chuột lên thẻ để xem trạng thái. Lỗi hiện ở cuối tab.

Mục **Tự động tắt** có bảy công tắc. Rê chuột lên từng mục để xem mô tả và trạng thái. Loop kiểm tra mỗi 15 giây.

- **Siri** mặc định **tắt**. Khi bật công tắc, Loop đặt "Hỏi Siri" về tắt trong cài đặt, chặn `com.apple.Siri.agent` bằng `launchctl disable` rồi đóng tiến trình Siri.app nếu nó vẫn xuất hiện. Tắt công tắc để trả lại cài đặt Siri trước đó. Loop **không bao giờ** đụng tới "Siri AI.app" (service `com.apple.campo`): trên macOS 27 chính tiến trình đó chạy cửa sổ Spotlight mà Cmd+Space mở ra, nên đóng hay disable nó làm Cmd+Space không còn hiện cửa sổ nữa (lỗi của bản 1.5.11 đến 1.5.18). Loop không đụng tới SIP, nên macOS vẫn có thể bật lại Siri sau khi cập nhật hệ thống.
- Loop đóng **Cua Driver** khi không còn lệnh `cua-driver` nào của Claude Code hay ChatGPT kết nối trong 1 phút, hoặc khi có kết nối nhưng Cua Driver không dùng CPU trong 5 phút.
- Với **Lima**, Loop tìm các máy ảo Lima đang chạy (cả Colima) qua tiến trình `limactl hostagent`. Máy ảo bị dừng bằng `limactl stop` (dùng `--force` nếu treo) khi trong 5 phút liền không có dấu hiệu dùng: CPU của máy ảo chỉ ở mức chạy không (dưới khoảng 4%), không có lệnh `docker`, `docker-compose`, `ssh` hay `limactl shell` đang chạy, và `docker ps` không có container nào chạy nền. Dù ai mở máy ảo cũng vậy. Ngoài ra, máy ảo mở khi đang có Claude Code chạy sẽ dừng sau khi Claude Code thoát hết hơn 30 giây; máy ảo đã chạy sẵn trước khi mở Loop không bị dừng theo cách này. Loop không bao giờ chặn máy ảo khởi động, Claude Code hay `colima start` bật lại bình thường.
- **Control Center** của macOS 27 rò rỉ bộ nhớ, tăng khoảng 100 MB mỗi ngày. Khi mức bộ nhớ thật (footprint, giống cột Memory của Activity Monitor) vượt 250 MB, Loop gửi SIGTERM cho nó; launchd mở lại ngay, menu bar chớp khoảng 1-2 giây và bộ nhớ về khoảng 30 MB. Cách nhau ít nhất 3 giờ giữa hai lần. Loop không phát hiện được lúc bạn đang mở bảng điều khiển nên có thể đóng nó đúng lúc đó.
- Công tắc **Test treo** đóng `swiftpm-testing-helper` và `xctest` mà tiến trình cha là launchd (lần chạy test đã mất) và đã chạy hơn 1 giờ. Chúng có thể giữ hàng trăm MB sau một lần `swift test` bị treo. Loop dùng SIGKILL vì tiến trình đó không còn gì để lưu và có thể bỏ qua SIGTERM. Test đang chạy bình thường có tiến trình cha khác nên không bị đụng tới.
- Với **http.server**, Loop đóng tiến trình `python -m http.server` khi 5 phút liền không có kết nối TCP nào đang mở và gần như không dùng CPU. Không chặn, chạy lại lệnh là có lại.
- Với **AdGuard**, Loop dùng `launchctl disable` rồi `bootout` cho hai mục đăng nhập của AdGuard (`TC3Q7MAJXF.com.adguard.safari.AdGuard.Helper`, `com.adguard.mac.adguard.loginhelper`) để nó không tự chạy lại sau khi đăng nhập. Không gỡ cài đặt gì. Tắt công tắc thì Loop bật lại hai mục đó (`launchctl enable`).

## Pomodoro

Mở lại **Loop.app** khi Loop đang chạy để hiện Pomodoro, kể cả khi chưa chạy phiên. Cửa sổ nằm ngay dưới đồng hồ nổi hoặc chuyển lên trên nếu thiếu chỗ. Khi đồng hồ ẩn, cửa sổ nằm dưới notch hoặc thanh menu trên màn hình có chuột. Khi đồng hồ đang hiện, bạn có thể rê chuột vào hoặc bấm chuột trái hay phải lên đồng hồ để mở cửa sổ. Rê chuột chỉ mở khi bạn không giữ nút chuột và không đang chụp màn hình. Khởi chạy Loop với đối số `--show-panel` mở cả Pomodoro và panel nhạc.

Sau khi chuột đã vào đồng hồ, cửa sổ hoặc khe giữa hai phần, đưa chuột ra ngoài vùng đó để đóng. Đang gõ trong ô việc mà đưa chuột ra ngoài thì giống như bấm **Enter**: lưu việc, bắt đầu hoặc tiếp tục đếm rồi đóng cửa sổ. Ngoài ô đó, cửa sổ giữ mở khi đang nhập liệu, mở khung sự kiện, mở menu thời lượng hoặc ô **Khác…**, chọn app hoặc giữ nút chuột để kéo. Bấm lại vào đồng hồ để đóng. Nếu vừa mở bằng cách rê chuột, lần bấm trong khoảng 0,6 giây đầu giữ cửa sổ mở. Khi cửa sổ đã đóng, rê chuột ra khỏi đồng hồ rồi quay lại để mở lại.

Trong lúc đồng hồ nổi đang hiện, Loop Menu giữ sẵn cửa sổ Pomodoro ở chế độ ẩn. Khi đóng cửa sổ, Loop giữ chữ trong ô việc và trở về tab **Đồng hồ**. Khi dừng phiên, helper thoát sau khi cửa sổ đóng.

- Bấm **⌥⌘2** ở bất cứ đâu để bắt đầu, tạm dừng hoặc chạy tiếp. Bấm **Enter** trong ô **Việc đang tập trung** để bắt đầu hoặc chạy tiếp và đóng cửa sổ. Lúc đang đếm, Enter chỉ đóng cửa sổ. Tạm dừng giữ nguyên thời gian còn lại và mở lại các app đang bị chặn. Bấm **⇧⌥⌘2** để dừng hẳn và xóa phiên đang chạy.
- Hết giờ tập trung thì chuyển sang giờ nghỉ rồi tự quay lại tập trung, cho tới khi dừng. Có tiếng báo mỗi lần đổi. Đồng hồ nổi màu đen hiện số đếm ngược mm:ss bằng chữ cam ngay dưới notch hoặc thanh menu. Giờ hiện tại và tên task là chữ xám đứng trước, theo dạng `18:28. tên task  25:00`. Trong **Cài đặt → Chung**, **Show task** hiện tên task và **Show time** hiện giờ hiện tại. Khi tắt tên task trên đồng hồ, rê chuột lên đồng hồ sẽ hiện tên task cho tới khi cửa sổ mở. Dừng phiên sẽ ẩn đồng hồ.
- Kéo đồng hồ nổi để đặt ở bất cứ đâu, kể cả lên vùng thanh menu; Loop nhớ chỗ đó và đồng hồ vẫn hiện khi thanh menu ẩn. Giữ **⌥ Option** và bấm đúp vào đồng hồ để đưa nó về dưới notch.
- Bấm nút **Nhạc** ở hàng dưới hoặc bên phải hàng tab Cài đặt để mở danh sách phát ngay bên trái nút, mép dưới thẳng hàng với nút, hoặc bên phải nút nếu thiếu chỗ. Panel nhạc nằm đè lên cửa sổ Pomodoro và đi theo khi cửa sổ di chuyển. Bấm lại nút, bấm **Esc** khi panel nhạc đang nhận bàn phím, hoặc bấm ra ngoài danh sách (kể cả chỗ khác trên cửa sổ Pomodoro) để đóng nó. Khe giữa hai cửa sổ vẫn tính là bên trong khi rê chuột. Hai cửa sổ tự đóng khi rê chuột ra ngoài vùng chung và giữ mở khi đang chọn tệp hoặc kéo bài.
- Bấm biểu tượng **Tập trung** hoặc **Nghỉ** ở góc dưới bên phải, hoặc bấm số phút nhỏ trên biểu tượng, để mở menu thời lượng. Menu **Tập trung** có các mốc 5, 10, 15, 20, 25, 30, 45, 60, 90, 120 phút. Menu **Nghỉ** có 5, 10, 15 phút. Mức đang dùng có dấu chọn. Chọn **Khác…** để nhập 1–180 phút tập trung (mặc định 25) hoặc 1–60 phút nghỉ (mặc định 5). Giá trị không hợp lệ giữ nguyên thời lượng cũ. Thời lượng mới áp dụng từ lần đếm kế tiếp.
- Ô **Việc đang tập trung** nằm trên cùng, chiếm trọn chiều rộng và canh giữa chữ. Loop nhớ tối đa 80 ký tự. Các ô nhập của cửa sổ và khung sự kiện hỗ trợ **⌘A**, **⌘C**, **⌘V**, **⌘X** và **⌘Z**. Bấm **⌘W** để đóng cửa sổ từ bất kỳ tab nào. Ở màn hình task và lịch, **Esc** đóng khung sự kiện trước nếu đang mở, hoặc đóng cửa sổ. Kéo vào nền cửa sổ để dời nó.
- Rê chuột vào ngày có sự kiện để xem giờ và tên các sự kiện. Đưa chuột ra khỏi ngày và khung thì khung tự đóng. Bấm trái vào ngày có sự kiện hoặc bấm trong danh sách để ghim khung. Rê chuột lên một dòng để hiện nút bút chì sửa sự kiện, nút **×** xoá sự kiện và tối đa ba dòng ghi chú trong ô nổi phía trên nếu có. Nếu có hơn sáu sự kiện, cuộn trong danh sách để xem thêm. Xoá sự kiện cuối cùng, bấm trái lại ngày đang chọn, bấm ra ngoài, trượt lịch hoặc bấm **Esc** đều đóng khung.
- Bấm phải hoặc giữ **Control** rồi bấm vào bất kỳ ngày nào để ghim khung nhập sự kiện mới. Bấm trái vào ngày trống cũng mở khung nhập. Hàng đầu là ô tên được đặt sẵn con trỏ. Hàng dưới có hai ô giờ **hh** : **mm** (điền sẵn giờ tròn kế tiếp, phút **00**) và nút **Lưu**. **Tab** đi từ tên đến giờ, phút rồi **Lưu**, **Shift+Tab** đi ngược lại, mũi tên lên xuống tăng giảm số. Chỉ cần gõ giờ rồi **Enter**: gõ 8 được hiểu là 08:00. Nút **‹** hiện khi ngày có sự kiện và đưa bạn về danh sách. Bấm **Enter** hoặc **Lưu** để lưu. Nếu ngày đã có sự kiện, Loop trở về danh sách. Nếu đây là sự kiện đầu tiên của ngày, khung đóng. Khi sửa sự kiện, Loop điền sẵn tên và giờ, đồng thời giữ lại ghi chú đã lưu.
- Lịch luôn hiện sáu tuần, từ thứ Hai đến Chủ nhật, với số tuần ISO 8601 ở cột bên trái. Khi mở, hàng đầu là tuần chứa mùng 1 tháng hiện tại. Cuộn lên để lùi một tuần, cuộn xuống để tiến một tuần. Đầu cột số tuần ghi tháng/năm (ví dụ **12/26**) của thứ Năm ở hàng thứ ba. Bấm vào đó để về tháng này.
- Ngày ngoài tháng đó hiện mờ hơn và vẫn bấm được. Hôm nay có màu cam, ngày đang chọn có nền nhẹ, và dưới ngày có sự kiện là các chữ nhỏ theo buổi của từng sự kiện: **S** sáng (05:00–11:59), **C** chiều (12:00–17:59), **T** tối (18:00–04:59), nhiều hơn năm sự kiện thì hiện bốn chữ rồi **+** (hôm nay màu cam). Trước giờ hẹn 10 phút, Loop nhắc trước bằng cùng kiểu thông báo, ghi **Còn 10 phút** (tắt ở **Cài đặt → Chung → Nhắc trước 10 phút**; sự kiện lưu khi còn từ 10 phút trở xuống thì không nhắc trước). Đến giờ, Loop phát âm Glass và hiện thông báo nhấp nháy ở vị trí đồng hồ, kể cả khi đồng hồ đang ẩn. Bấm vào thông báo để tắt và xem sự kiện kế tiếp nếu có.
- Bấm bánh răng ở góc dưới bên phải để mở **Cài đặt**, gồm **Chung**, **Thống kê**, **Block Apps** và **Tiến trình nền**. Trong Cài đặt, nút Nhạc và bánh răng nằm bên phải hàng tab. Cửa sổ co theo nội dung khi đổi tab và giữ nguyên cạnh trên. Bấm lại bánh răng đang sáng hoặc bấm **Esc** để trở về màn hình task và lịch.
- Trong **Block Apps**, mỗi thẻ hiện biểu tượng và tên app. Bấm thẻ **+** nằm sau app cuối cùng để thêm app từ thư mục Applications. Bấm **×** trên thẻ để bỏ chặn. Khi bắt đầu giờ tập trung, Loop yêu cầu các app đó đang chạy thoát bình thường, nên app còn hỏi lưu tài liệu sẽ chưa đóng hẳn và Loop hỏi lại sau mỗi 3 giây (để không mất tài liệu chưa lưu). Còn app bạn MỞ trong giờ tập trung thì bị buộc tắt ngay bằng tín hiệu SIGKILL (không app nào bỏ qua được) ngay khi nó xuất hiện trong danh sách tiến trình, tức trước cả khi cửa sổ kịp hiện. Loop không có cách chặn hẳn từ trước khi khởi động, vì việc đó cần quyền Endpoint Security của Apple mà app tự ký không có. Giờ nghỉ và lúc tạm dừng mở lại bình thường; app mở lúc tạm dừng sẽ bị tắt khi bấm tiếp tục. Chặn tối đa 8 app. Không chặn được Loop và Finder.
- Trong **Cài đặt → Thống kê**, Loop cộng thời gian tập trung theo ngày. Tab hiện tổng **Hôm nay** và **7 ngày** dạng hh:mm, cùng số phiên hôm nay. Trên biểu đồ 7 ngày, cột hôm nay màu cam và luôn hiện thời lượng. Rê chuột lên cột ngày khác để xem thời lượng. **Bấm đúp vào đồng hồ nổi** để mở thẳng tab này. Dừng hoặc tạm dừng giữa chừng vẫn tính phần thời gian đã tập trung (dưới 5 giây thì không tính). Số phiên chỉ đếm các giờ tập trung đã chạy hết. Dữ liệu chỉ nằm trên máy.
- Bấm **Ctrl + Z** để chụp màn hình khi cửa sổ Pomodoro đang mở thì cửa sổ vẫn ở yên, nên chụp được cả nó.
- Nếu đóng Loop giữa lúc đang đếm, lần mở sau Loop tiếp tục nếu chưa hết giờ.

## Build

Cần macOS 13 trở lên và Xcode Command Line Tools.

```sh
./Tools/build.sh
```

Mở **Loop.app** ở thư mục dự án. Build ký ad-hoc và gắn yêu cầu chữ ký theo mã định danh của từng gói, nên quyền ghi màn hình đã cấp vẫn còn sau khi build lại. Lần đầu sau khi đổi sang cách ký này, hãy xóa Loop Capture khỏi danh sách Ghi màn hình rồi cấp lại. Bản build hỗ trợ cả Apple silicon và Intel.

Các tệp WAV có sẵn trong repo. Để tạo lại âm nền, chạy `python3 Tools/generate-sounds.py`.
