# Hướng dẫn nhanh VanKey

Đọc một lần trước khi bắt đầu. Các mục ở dưới đi theo thứ tự quan trọng nhất trước.

## Cài app

Chỉ tải từ [bản phát hành mới nhất trên GitHub](https://github.com/kivie9/VanKey/releases/latest) hoặc qua [vankey.onigix.com](https://vankey.onigix.com).

- **Android (7.0 trở lên):** tải file `...-android.apk`, mở trên điện thoại. Khi được hỏi, cho phép trình duyệt hoặc trình quản lý file cài ứng dụng.
- **Windows:** tải file `...-windows-setup.exe` rồi chạy, không cần quyền quản trị. Bộ cài chưa được ký số nên SmartScreen sẽ cảnh báo: kiểm tra đúng là file tải từ trang trên, rồi chọn **More info → Run anyway** (**Thông tin thêm → Vẫn chạy**).
- **Không muốn cài trên Windows:** tải file `...-windows-portable.zip`, giải nén và chạy `vankey.exe`.
- **iPhone, iPad:** chưa có bản cài.

## 1. Ba điều phải nhớ

1. **Mật khẩu kho và mã khôi phục là hai thứ duy nhất mở được kho.** Không ai lấy lại được, kể cả nhà phát triển. Mất cả hai là mất dữ liệu.
2. **Lưu mã khôi phục ngoài điện thoại.** Lúc tạo kho app chỉ hiện mã một lần. Chép mã rồi cất vào sổ khôi phục (xem [recovery-sheet.md](recovery-sheet.md)), không lưu trong ảnh chụp hay ghi chú trên máy.
3. **Sao lưu mã hóa định kỳ.** Cài đặt → Dữ liệu → Xuất và sao lưu → Sao lưu mã hóa. File này được mã hóa bằng mật khẩu kho và mã khôi phục. Cách khôi phục: **Cài đặt → Dữ liệu → Nhập dữ liệu → Chọn file**, chọn file `.vkv`, rồi nhập mật khẩu kho hoặc mã khôi phục **của lúc tạo file**. App chỉ thêm vào kho đang dùng, không sửa hay xóa mục nào: mục đang thiếu được thêm lại, mục trong thùng rác được đưa ra, mục khác nội dung được thêm thành bản riêng.

## 2. Tạo kho lần đầu

1. Mở VanKey, chọn tạo tài khoản trên máy chủ VanKey (hoặc đổi sang máy chủ riêng của bạn). Đã có tài khoản thì chọn đăng nhập.
2. Đặt tên đăng nhập và mật khẩu. Một mật khẩu dùng cho cả tài khoản và kho, nên chọn mật khẩu dài, nhớ được, và không dùng ở nơi khác.
3. Chép mã khôi phục hiện ra. Đánh dấu ô "Tôi đã lưu mã khôi phục ở nơi an toàn" rồi bấm **Bắt đầu dùng** (nút chỉ bật sau khi đánh dấu).
4. Ghi mã vào sổ khôi phục và cất sổ ở nơi an toàn.

## 3. Chuyển từ Google Authenticator

1. Trong Google Authenticator chọn **Xuất tài khoản**, chọn các mục cần chuyển.
2. Trong VanKey bấm **+ → Quét QR**. Có thể chụp màn hình mã QR rồi chọn ảnh.
3. So vài mã 2FA với app cũ. Khi đã khớp, mới xóa app cũ.
4. **Xóa link và ảnh chụp mã QR xuất ra** sau khi xong. Chúng chứa bí mật 2FA.

## 4. Đồng bộ giữa các máy

- Đã đăng nhập máy chủ thì app tự đồng bộ. Xem trạng thái ở **Cài đặt → Dữ liệu → Đồng bộ**.
- Máy mới: đăng nhập bằng cùng tên đăng nhập và mật khẩu, app tải kho về.
- Khi hai máy sửa cùng một mục, app hiện màn xung đột để bạn chọn bản giữ lại.
- Mất điện thoại: trên máy còn lại vào **Cài đặt → Dữ liệu → Đồng bộ → Thiết bị đã đăng nhập** và gỡ máy bị mất. Sau đó đổi mật khẩu kho nếu nghi bị lộ.

- **Máy chủ từ chối phiên đăng nhập** (phiên hết hạn, máy bị gỡ, hoặc tài khoản không còn): kho trên máy vẫn còn, app hiện thông báo để bạn chọn.
  - **Đăng nhập lại:** tài khoản còn thì nối lại và đồng bộ tiếp.
  - **Tạo lại tài khoản:** dùng đúng mật khẩu đang mở kho; app hỏi lại máy chủ và tên đăng nhập trước khi tải kho lên. Dùng nhiều máy thì làm trước ở máy có dữ liệu và mật khẩu mới nhất, rồi đăng nhập lại ở các máy còn lại. Mục đã xóa vĩnh viễn có thể hiện lại cho tới khi máy đã biết lệnh xóa nối lại.
  - **Xuất bản sao lưu** hoặc **Chỉ dùng trên máy này:** không tải gì lên.
  - Đừng **Đăng xuất** khi chưa có bản sao lưu: đăng xuất xóa kho trên máy.

## 5. Mở khóa và bảo vệ

- Mở bằng vân tay hoặc Windows Hello chỉ là lối vào nhanh. Vẫn cần mật khẩu kho khi đổi vân tay trên máy.
- Trước một số thao tác nhạy cảm, app hỏi lại mật khẩu hoặc sinh trắc nếu bạn đã xác thực quá 2 phút trước.
- **Lịch sử mở khóa** (Cài đặt → Bảo mật): xem lúc nào, trên máy nào, mở bằng cách gì, và các lần nhập sai. Lịch sử được mã hóa và lưu tách khỏi kho. Dùng máy chủ VanKey thì thấy lịch sử của mọi máy (500 dòng gần nhất). Sau khi mở khóa, app báo nếu trước đó có lần nhập sai. Bản web cũng xem được (mục **Lịch sử** ở thanh bên, tab **Mở khóa**) nhưng không ghi lần mở của chính nó. Đây là dấu hiệu để phát hiện bất thường, không phải bằng chứng chắc chắn. Thấy lần mở lạ thì đổi mật khẩu kho và gỡ thiết bị lạ.
- Bật **tự khóa** (mặc định 5 phút). Không để kho mở khi đưa máy cho người khác.
- Quên mật khẩu kho: ở màn mở khóa bấm **Quên mật khẩu? Dùng mã khôi phục**, nhập mã, rồi đặt mật khẩu mới và **tạo mã khôi phục mới**. Mã cũ không dùng lại được.

## 6. Mục khi quên hoặc mất thiết bị

| Tình huống | Việc cần làm |
|---|---|
| Quên mật khẩu kho, còn mã khôi phục | Dùng mã khôi phục ở màn mở khóa, đặt mật khẩu mới, tạo mã khôi phục mới |
| Quên cả hai | Không mở được kho. Vào lại từng dịch vụ bằng mã dự phòng của dịch vụ đó, rồi tạo kho mới |
| Mất điện thoại | Gỡ máy đó trong Thiết bị đã đăng nhập, đổi mật khẩu kho |
| Muốn xóa tài khoản máy chủ | Cài đặt → Dữ liệu → Đồng bộ → Xóa tài khoản (không hoàn tác được) |

## 7. Lịch nên làm

- **Mỗi 3 tháng:** thử mở kho bằng mã khôi phục, ghi ngày vào sổ khôi phục.
- **Mỗi lần đổi mật khẩu kho:** cập nhật sổ khôi phục.
- **Trước khi xóa app hoặc đổi máy:** đảm bảo kho đã đồng bộ lên máy chủ và đăng nhập thử được trên máy khác.

## 8. Những điều app không làm

- Không gửi mật khẩu hay dữ liệu kho ra ngoài khi không bật đồng bộ.
- Không có phân tích hay báo lỗi tự động.
- Kiểm tra mật khẩu rò rỉ chỉ gửi 5 ký tự đầu của mã băm tới HaveIBeenPwned.

Câu hỏi thường gặp đầy đủ hơn nằm trong màn **Cài đặt → Hỗ trợ**.
