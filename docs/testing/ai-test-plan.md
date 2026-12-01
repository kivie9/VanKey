# Bộ test case cho AI

Tài liệu này để giao việc test VanKey cho một AI. AI chỉ cần đọc file này, không cần đọc lại cả dự án.

## Cách giao việc

Mở phiên AI mới trong thư mục dự án và gửi một trong các câu sau:

| Mục đích | Câu lệnh |
|---|---|
| Kiểm tra nhanh | `Đọc docs/testing/ai-test-plan.md và chạy các case P1 trên Android emulator.` |
| Test đầy đủ | `Đọc docs/testing/ai-test-plan.md và chạy toàn bộ case trên Android emulator.` |
| Test một phần | `Đọc docs/testing/ai-test-plan.md và chạy nhóm SYNC và BAK.` |
| Chỉ test tự động | `Đọc docs/testing/ai-test-plan.md và chạy nhóm AUTO.` |

AI cần quyền chạy lệnh. Test giao diện Android còn cần emulator (xem [Chuẩn bị](#2-chuẩn-bị-môi-trường)). Không có emulator thì xem [mục 2.4](#24-khi-không-có-emulator).

## 1. Quy tắc bắt buộc cho AI

1. **Không thao tác trên thiết bị thật.** Chạy `adb devices` trước. Chỉ làm việc với thiết bị có tên `emulator-…`, và luôn ghi `adb -s emulator-XXXX` trong mọi lệnh. Không có emulator thì làm theo [mục 2.4](#24-khi-không-có-emulator). Gỡ app hoặc xóa dữ liệu trên điện thoại thật làm mất kho.
2. **Không chạy `app/scripts/install-android.cmd` và `app/scripts/build-windows.cmd`.** Script đầu cài lên điện thoại đang cắm. Script sau cài đè lên VanKey đang dùng trên máy tính.
3. **Không chạy app Windows bằng tài khoản Windows chính.** Mọi bản VanKey trên Windows, kể cả bản `flutter run`, dùng chung kho tại `%APPDATA%\com.vankey\vankey`. Chỉ test trong Windows Sandbox, một tài khoản Windows riêng cho test, hoặc một bản dựng tách riêng: dựng từ bản sao của `app/`, đổi `ProductName` (`windows/runner/Runner.rc`), tên khóa Windows Hello (`hello_vault.cpp`), tên mutex và tiêu đề cửa sổ (`main.cpp`); kiểm tra `ProductName` của file exe vừa dựng **trước khi chạy**.
4. **Không dùng máy chủ thật** (`vankeyapp.onigix.com`, `vankey.devcloudly.workers.dev`). Màn đầu mặc định chọn máy chủ VanKey, nên phải đổi sang máy chủ cục bộ **trước khi** đăng ký hay đăng nhập. Không chạy `npm run deploy`, `db:migrate` hay `backup:setup`.
5. **Chỉ dùng dữ liệu giả** ở [mục 3](#3-dữ-liệu-test). Không dùng mật khẩu, khóa 2FA hay file xuất thật.
6. **Chỉ test, không sửa code, không commit.** Gặp lỗi thì ghi vào báo cáo rồi chạy tiếp case khác.
7. **Báo cáo trung thực.** Case không chạy được ghi `BỎ QUA` kèm lý do. Không ghi `ĐẠT` khi chưa thấy kết quả. Kết quả đạt của test tự động không áp dụng cho case giao diện.
8. **Hỏi trước khi tải hoặc cài** công cụ mới (system image, emulator), kèm tên và dung lượng.

## 2. Chuẩn bị môi trường

Các lệnh viết cho PowerShell, bắt đầu từ thư mục gốc của dự án. Android SDK nằm ở đường dẫn ghi trong `app/android/local.properties` (dòng `sdk.dir`).

### 2.1 Máy chủ cục bộ

Chạy ở một cửa sổ riêng (hoặc chạy nền):

```powershell
node server/dev/serve.ts 8787
```

- Thấy dòng `LISTENING 8787` là máy chủ đã sẵn sàng. Cần Node 22.6 trở lên.
- Dữ liệu chỉ nằm trong bộ nhớ: **tắt máy chủ là mất hết tài khoản.** Dùng đặc điểm này để test case SYNC-08.
- Máy chủ cho phép đăng ký tự do. Để test mã mời thì đặt biến môi trường `REGISTER_CODE` trước khi chạy máy chủ.
- Test bản web thì chạy `npm --prefix server run build:web` trước, rồi mở `http://localhost:8787/app/`.

### 2.2 Android emulator

Cách cài này **chưa được chạy thử trên máy này**. Nếu máy chưa có emulator, dùng `sdkmanager` trong `cmdline-tools` để cài gói `emulator` và một system image `x86_64`, rồi tạo máy ảo bằng `avdmanager`. Hỏi người dùng trước khi tải.

Build và cài (thay `emulator-5554` bằng tên thật). Dùng bản release vì Argon2id chạy rất chậm ở bản debug:

```powershell
cd app; flutter build apk --release
```

```powershell
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-release.apk
```

```powershell
adb -s emulator-5554 reverse tcp:8787 tcp:8787
```

Trong app: ở màn đầu bấm nút **Máy chủ: …**, chọn **Tự dựng máy chủ (self-host)**, nhập `http://127.0.0.1:8787`. App chỉ cho phép `http` với `localhost`, `127.0.0.1` và `10.0.2.2`.

Cần hai thiết bị (nhóm SYNC) thì chạy hai emulator và lặp lại ba lệnh trên cho từng máy. Có thể dùng bản web làm máy xem thứ hai, nhưng bản web chỉ đọc.

### 2.3 Điều khiển và quan sát

- App **chặn chụp màn hình** theo mặc định, nên `adb shell screencap` có thể ra ảnh đen. Sau khi tạo kho, tắt **Cài đặt → Bảo mật → Chặn chụp màn hình**. Sau case SEC-08, tắt lại tùy chọn này.
- Với các màn trước khi mở được Cài đặt, thử `adb -s emulator-5554 shell uiautomator dump` để đọc chữ và tọa độ. Cách này chưa được kiểm chứng với app này. Nếu không đọc được thì ghi rõ vào báo cáo.
- Dùng `adb shell input tap/text/keyevent` để thao tác.
- Xem lỗi bằng `adb -s emulator-5554 logcat`. Logcat không được chứa mật khẩu, mã khôi phục hay khóa 2FA (case SEC-10).

### 2.4 Khi không có emulator

Áp dụng khi máy không có emulator, hoặc người dùng không đồng ý cài. **Không chuyển sang điện thoại thật.** Chạy theo thứ tự sau:

| Nhóm | Cách xử lý |
|---|---|
| AUTO | Chạy đầy đủ |
| WIN | Chạy nếu có Windows Sandbox hoặc tài khoản Windows riêng cho test (quy tắc 3, xem [mục 2.5](#25-windows-sandbox-và-tài-khoản-windows-riêng)). Không có thì ghi `BỎ QUA` |
| WEB | Bản web chỉ đọc nên cần tài khoản đã có kho, tạo từ app. Chỉ chạy khi nhóm WIN đã tạo được tài khoản trên cùng máy chủ cục bộ đang chạy. Nếu không thì ghi `BỎ QUA` |
| ACC, LOCK, ITEM, OTP, SEC, BAK, SYNC, UI | Ghi `BỎ QUA` với lý do không có emulator. Các case được `WIN-02` chạy lại trên Windows thì ghi kết quả ở `WIN-02`, không tính cho Android |

Test tự động đạt không thay cho kết quả của case giao diện. Ở cột **Ghi chú**, có thể nêu tên file test trong `app/test/` kiểm tra cùng chức năng, nhưng kết quả case vẫn là `BỎ QUA`. Phần **Tổng kết** của báo cáo phải ghi rõ giao diện Android chưa được test.

### 2.5 Windows Sandbox và tài khoản Windows riêng

Cách chạy này **chưa được kiểm chứng**.

- App chỉ cho phép `http` với địa chỉ cục bộ, và máy chủ test chỉ nghe ở `127.0.0.1`. Với Windows Sandbox, vì vậy phải **chạy máy chủ cục bộ ngay trong Sandbox**.
- Trong Sandbox cần Node 22.6 trở lên và hai thư mục `server/dev`, `server/src` (giữ nguyên cấu trúc). Máy chủ test không cần `npm install`. Hỏi người dùng trước khi tải Node.
- Test bản web thì build ở máy chính (`npm --prefix server run build:web`), rồi sao chép thêm `server/public`.
- Trong app, chọn máy chủ tự dựng `http://127.0.0.1:8787`.
- Đóng Sandbox là mất toàn bộ dữ liệu bên trong. Sao chép báo cáo ra ngoài trước khi đóng.
- Nếu AI không điều khiển được giao diện trong môi trường này thì ghi `BỎ QUA` kèm lý do.

## 3. Dữ liệu test

Toàn bộ dữ liệu trong mục này là dữ liệu giả, chỉ dùng với máy chủ cục bộ.

| Tên | Giá trị |
|---|---|
| Tên đăng nhập | `aitest01`, `aitest02` |
| Mật khẩu kho | `Cay-Tre-Xanh-Mat-92` |
| Mật khẩu mới (khi test đổi) | `Thuyen-Giay-Qua-Song-47` |
| Mật khẩu quá ngắn | `Ab1!xyz` |
| Mật khẩu dễ đoán | `aaaaaaaaaaaa` |
| Khóa 2FA | `JBSWY3DPEHPK3PXP` |
| Khóa 2FA sai | `ABC018!!` |

Link `otpauth` (lưu thành `links.txt`):

```text
otpauth://totp/ExampleA:user1?secret=JBSWY3DPEHPK3PXP&issuer=ExampleA
otpauth://totp/ExampleB:user2?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&issuer=ExampleB&digits=8&period=60
```

File CSV (lưu thành `items.csv`):

```text
name,username,password,url,notes
Trang A,an@example.com,Gia-Lap-111-Xyz,https://a.example.com,ghi chu mot
"Trang B, co dau phay",binh@example.com,"Mk""co-ngoac-222",https://b.example.com,"dong 1
dong 2"
Đường dây nội bộ,chi@example.com,Gia-Lap-333-Xyz,https://c.example.com,tiếng Việt có dấu
```

Tính mã TOTP chuẩn (SHA-1, 6 số, chu kỳ 30 giây) để so với app:

```powershell
node -e "const c=require('crypto');const A='ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';let b='';for(const ch of 'JBSWY3DPEHPK3PXP')b+=A.indexOf(ch).toString(2).padStart(5,'0');const k=Buffer.from(b.match(/.{8}/g).map(x=>parseInt(x,2)));const t=Buffer.alloc(8);t.writeBigUInt64BE(BigInt(Math.floor(Date.now()/30000)));const h=c.createHmac('sha1',k).update(t).digest();const o=h[19]&15;console.log(String((h.readUInt32BE(o)&0x7fffffff)%1e6).padStart(6,'0'))"
```

Giờ của emulator phải khớp giờ máy tính để hai mã trùng nhau.

Cần nhiều dữ liệu thì dùng **Cài đặt → Dữ liệu → Nạp dữ liệu mẫu**.

## 4. Test case

**P1**: chạy mọi lần. Lỗi ở đây có thể làm mất hoặc lộ dữ liệu, hoặc không vào được app. **P2**: chạy khi test đầy đủ. Nhãn trên giao diện ghi theo tiếng Việt.

### AUTO: test tự động

| ID | P | Lệnh (chạy từ thư mục gốc) | Mong đợi |
|---|---|---|---|
| AUTO-01 | P1 | `cd app; flutter analyze` | Không có lỗi |
| AUTO-02 | P1 | `cd app; flutter test` | Mọi test đạt. Ghi số test đạt và số test bỏ qua. Cần Node vì có test đầu cuối |
| AUTO-03 | P1 | `cd server; npm install; npm test` | Mọi test đạt |
| AUTO-04 | P2 | `cd server; npm run check; npm run build:web` | Không có lỗi kiểu, build thành công |

Nếu có test lỗi, chạy lại 3 lần. Ghi tên test và số lần lỗi.

### ACC: tạo tài khoản và mã khôi phục

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| ACC-01 | P1 | Chọn máy chủ cục bộ, chọn **Tạo tài khoản**, nhập `aitest01` và mật khẩu kho hai lần | Hiện màn mã khôi phục. **Lưu lại mã cho các case sau** |
| ACC-02 | P1 | Ở màn mã khôi phục, thử bấm **Bắt đầu dùng** khi chưa đánh dấu ô xác nhận | Nút bị tắt. Đánh dấu xong mới bấm được và vào kho trống |
| ACC-03 | P2 | Tạo tài khoản với mật khẩu quá ngắn, rồi mật khẩu dễ đoán | Cả hai bị từ chối, có lời báo rõ (tối thiểu 10 ký tự, đủ khó) |
| ACC-04 | P2 | Nhập hai mật khẩu khác nhau | Báo **Chưa khớp**, không tạo được |
| ACC-05 | P2 | Tên đăng nhập `ab`, `_abc`, `co dau cach` | Bị từ chối kèm quy tắc (6–32 ký tự: chữ thường, số, `.` `_` `-`; bắt đầu bằng chữ hoặc số). `abcde` cũng bị từ chối khi tạo mới; ở màn đăng nhập tên 3 ký tự vẫn được nhận |
| ACC-06 | P2 | Tạo tài khoản trùng tên `aitest01` trên thiết bị hoặc dữ liệu app sạch | Bị từ chối, không ghi đè tài khoản cũ |
| ACC-07 | P1 | Đăng nhập sai mật khẩu vào tài khoản có sẵn | Báo sai tên đăng nhập hoặc mật khẩu, không vào được |

### LOCK: khóa và mở khóa

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| LOCK-01 | P1 | **Khóa ngay**, mở lại bằng mật khẩu đúng | Vào kho, dữ liệu còn đủ |
| LOCK-02 | P1 | Tắt hẳn app (`am force-stop com.vankey.vankey`), mở lại, khi tự khóa đang ở mức mặc định | Phải nhập mật khẩu |
| LOCK-03 | P1 | Nhập sai mật khẩu 4 lần liên tiếp | Lần 1–2 chỉ báo sai. Từ lần 3 phải chờ 5 giây, lần 4 chờ 10 giây, tăng gấp đôi đến tối đa 300 giây |
| LOCK-04 | P2 | Đang phải chờ thì tắt hẳn app rồi mở lại | Vẫn phải chờ, thời gian chờ không bị đặt lại |
| LOCK-05 | P1 | Đặt **Tự khóa** là 30 giây, đưa app xuống nền 40 giây rồi mở lại | Kho đã khóa |
| LOCK-06 | P2 | Chọn **Không tự khóa** | Hiện cảnh báo, phải xác nhận. Chọn **Giữ tự khóa** thì không đổi |
| LOCK-07 | P1 | **Quên mật khẩu? Dùng mã khôi phục**, nhập mã đúng, đặt mật khẩu mới | Vào được kho và được cấp mã khôi phục mới. Mật khẩu cũ và mã cũ không mở được nữa |
| LOCK-08 | P2 | Nhập mã khôi phục sai định dạng, rồi đúng định dạng nhưng sai mã | Báo lỗi, không mở được |

### ITEM: quản lý mục

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| ITEM-01 | P1 | Thêm đủ các loại: Tài khoản, Khóa/API, Ví tiền mã hóa, Thẻ ngân hàng, Wi-Fi, Ghi chú. Khóa app rồi mở lại | Mọi mục và mọi trường còn đúng, kể cả tiếng Việt và ghi chú nhiều dòng |
| ITEM-02 | P1 | Sửa một mục, tắt hẳn app sau khoảng 2 giây, mở lại | Thay đổi còn nguyên |
| ITEM-03 | P1 | Xóa một mục vào thùng rác, bấm **Hoàn tác** | Mục trở lại |
| ITEM-04 | P1 | Xóa vào thùng rác, vào **Thùng rác**, bấm **Khôi phục** | Mục trở lại đủ dữ liệu |
| ITEM-05 | P1 | **Xóa vĩnh viễn** một mục và thử **Hủy** ở hộp xác nhận trước | Hủy thì còn. Xác nhận thì mất, không ảnh hưởng mục khác |
| ITEM-06 | P2 | **Dọn sạch** thùng rác | Có xác nhận, ghi đúng số mục. Chỉ mục trong thùng rác bị xóa |
| ITEM-07 | P2 | Đổi mật khẩu một mục 11 lần | **Lịch sử mật khẩu** giữ tối đa 10 mật khẩu gần nhất. **Dùng lại** khôi phục đúng giá trị |
| ITEM-08 | P2 | Thêm trường tùy ý, đổi tên, xóa trường | Lưu đúng |
| ITEM-09 | P2 | Gắn thẻ, đổi tên thẻ, đổi màu, xóa thẻ | Xóa thẻ không xóa mục, chỉ chuyển sang không có thẻ |
| ITEM-10 | P2 | Tìm `duong day` khi có mục `Đường dây nội bộ`. Tìm một từ chỉ có trong **Ghi chú bảo mật** | Tìm không dấu ra mục. Không tìm theo nội dung ghi chú bảo mật |
| ITEM-11 | P2 | Thử lọc theo loại và thẻ, các kiểu sắp xếp, yêu thích, **Đặt lại** | Danh sách đúng với lựa chọn |
| ITEM-12 | P2 | Tạo hai mục trùng nhau, vào **Mục trùng lặp**, gộp giữ bản mới nhất | Còn bản mới nhất, bản cũ nằm trong thùng rác. Mục chỉ dùng chung mật khẩu thì chỉ cảnh báo |
| ITEM-13 | P2 | Tạo mật khẩu: đổi độ dài và từng nhóm ký tự, bật bỏ ký tự dễ nhầm | Kết quả đúng với tùy chọn, **Tạo lại** cho giá trị khác |

### OTP: mã 2FA

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| OTP-01 | P1 | Thêm mục với khóa 2FA test | Mã trùng với lệnh ở mục 3, đổi đúng mỗi 30 giây |
| OTP-02 | P1 | Nhập hai link `otpauth` trong `links.txt` | Mục thứ hai hiện 8 số, chu kỳ 60 giây |
| OTP-03 | P2 | Nhập khóa 2FA sai | Báo không hợp lệ, không lưu |
| OTP-04 | P2 | Thêm lần nữa một khóa đã có | Cảnh báo trùng, có lựa chọn dùng mục có sẵn hoặc vẫn lưu |
| OTP-05 | P2 | **Quét QR → Chọn ảnh QR có sẵn** với ảnh QR tạo từ link test. Thử thêm ảnh không có QR | Ảnh đúng thì thêm được mục. Ảnh sai thì báo không tìm thấy mã QR |
| OTP-06 | P2 | **Hiện mã QR** và **Chuyển sang Google Authenticator**, giải mã ảnh QR | Nội dung khớp khóa gốc, có cảnh báo QR chứa khóa bí mật |
| OTP-07 | P2 | Bấm vào mã 2FA | Chép đúng mã đang hiện, có thông báo đã chép |

### SEC: bảo vệ dữ liệu

Hộp **Xác thực để tiếp tục** không hỏi lại trong 2 phút sau lần xác thực gần nhất. Case nào cần hộp này xuất hiện thì đợi hơn 2 phút.

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| SEC-01 | P1 | Đợi hơn 2 phút, rồi hiện hoặc chép mật khẩu | Phải xác thực. Bấm **Hủy** hoặc nhập sai thì không hiện, không chép |
| SEC-02 | P1 | Đợi hơn 2 phút, thử sửa, xóa vào thùng rác, xóa vĩnh viễn, gộp mục trùng | Mỗi thao tác đều hỏi xác thực |
| SEC-03 | P1 | Ngay sau khi xác thực, xuất CSV, xuất link 2FA, tạo mã khôi phục mới | Vẫn hỏi lại **mọi lần** |
| SEC-04 | P1 | Hiện một mật khẩu, sau đó không thao tác hơn 30 giây | Tự ẩn lại |
| SEC-05 | P1 | Chép mật khẩu, đợi hơn 30 giây rồi dán. Lặp lại nhưng chép chữ khác trong lúc đợi | Lần đầu clipboard đã bị xóa. Lần sau chữ khác vẫn còn |
| SEC-06 | P1 | Sau khi tạo vài mục, sao chép file dữ liệu của app (chỉ được nếu emulator cho `adb root`) và tìm mật khẩu, khóa 2FA test | Không tìm thấy các giá trị này ở dạng đọc được |
| SEC-07 | P1 | Ghi lại request giữa app và máy chủ cục bộ (ví dụ qua một proxy log nhỏ) khi đăng ký và đồng bộ | Không có mật khẩu kho, mã khôi phục, mật khẩu mục hay khóa 2FA dạng đọc được |
| SEC-08 | P2 | Bật **Chặn chụp màn hình**, chạy `screencap`, xem danh sách app gần đây | Nội dung bị che |
| SEC-09 | P2 | **Kiểm tra bảo mật** với một mật khẩu yếu và hai mục dùng chung mật khẩu. Chạy **Kiểm tra rò rỉ trên mạng** (cần mạng; gọi dịch vụ thật HaveIBeenPwned nên chỉ dùng dữ liệu giả) | Phát hiện đúng. Có hỏi trước khi gọi mạng |
| SEC-10 | P1 | Xem logcat sau khi chạy ACC, LOCK, ITEM | Không có mật khẩu, mã khôi phục, khóa 2FA. Không có crash |
| SEC-11 | P2 | Xem **Lịch sử mở khóa** sau khi có lần nhập sai | Ghi đúng thời gian, cách mở, lần sai. Sau khi mở có thông báo số lần nhập sai |

### BAK: nhập, xuất, sao lưu

Đây là nhóm quan trọng nhất để chống mất dữ liệu.

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| BAK-01 | P1 | **Xuất và sao lưu → Sao lưu mã hóa (.vkv)** | Lưu được file. Tìm trong file không thấy mật khẩu hay khóa 2FA test |
| BAK-02 | P1 | Xóa vĩnh viễn một mục, chuyển một mục vào thùng rác, sửa một mục. Sau đó nhập file `.vkv`, mở bằng mật khẩu kho | Màn xem trước ghi đúng số lượng. Mục thiếu được thêm lại, mục trong thùng rác được đưa ra, mục đã sửa giữ nguyên và bản cũ thành bản riêng có ghi `(bản sao lưu)` |
| BAK-03 | P1 | Khôi phục `.vkv` bằng mã khôi phục | Mở được |
| BAK-04 | P1 | Mở `.vkv` bằng mật khẩu sai. Mở một file `.vkv` đã bị sửa vài byte | Báo lỗi rõ, kho hiện tại không đổi, không crash |
| BAK-05 | P2 | Đổi mật khẩu kho, rồi mở file `.vkv` tạo trước đó | Chỉ mở được bằng mật khẩu cũ (hoặc mã khôi phục lúc tạo file) |
| BAK-06 | P1 | Nhập `items.csv` | Đủ 3 mục, đúng dấu phẩy, ngoặc kép, ghi chú hai dòng và tiếng Việt |
| BAK-07 | P2 | Nhập lại đúng file đó | Mục trùng được bỏ chọn sẵn |
| BAK-08 | P2 | Xuất CSV rồi nhập vào kho test khác | Có cảnh báo không mã hóa. Dữ liệu tài khoản và 2FA khớp. Ghi rõ trường nào không giữ được |
| BAK-09 | P2 | Nhập file rỗng, file ảnh, JSON hỏng | Báo lỗi dễ hiểu, không crash, kho không đổi |
| BAK-10 | P2 | Tự tạo file giả theo định dạng Aegis, 2FAS, Bitwarden, KeePass XML (tham khảo `app/test/core/import_export/`) | Nhập đúng số mục và khóa 2FA. Mục không hỗ trợ được báo bỏ qua |

### SYNC: đồng bộ

Cần hai thiết bị A và B cùng tài khoản.

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| SYNC-01 | P1 | A có sẵn dữ liệu. B đăng nhập cùng tài khoản | B tải về đủ mục |
| SYNC-02 | P1 | Thêm, sửa, xóa ở A rồi đồng bộ B, và ngược lại | Hai máy giống nhau |
| SYNC-03 | P1 | Cắt kết nối của B (`adb -s … reverse --remove tcp:8787`; **không tắt máy chủ** vì sẽ mất dữ liệu), thêm mục ở B, chạy lại lệnh `reverse` để nối | Khi mất mạng app vẫn dùng được, không báo bị đăng xuất. Nối lại thì mục lên A |
| SYNC-04 | P1 | Cắt mạng B, sửa cùng một mục ở cả A và B theo hai cách, nối lại | Báo xung đột, tự chọn bản mới hơn, xem và đổi được sang bản kia. Không mất dữ liệu mà không có thông báo |
| SYNC-05 | P1 | Xóa vĩnh viễn một mục ở A trong lúc B mất mạng, rồi nối lại | Mục không sống lại ở máy nào |
| SYNC-06 | P1 | Đổi mật khẩu kho ở A | B phải đăng nhập lại. Mật khẩu mới dùng được, mật khẩu cũ bị từ chối |
| SYNC-07 | P1 | A gỡ B trong **Thiết bị đã đăng nhập** | B mất quyền đồng bộ, được báo phiên bị từ chối, kho trên B vẫn còn |
| SYNC-08 | P1 | Khởi động lại máy chủ cục bộ (mất mọi tài khoản), mở app. Chọn **Tạo lại tài khoản** | Kho trên máy còn nguyên. Có hỏi lại máy chủ và tên đăng nhập trước khi tải lên. Sau đó đủ dữ liệu |
| SYNC-09 | P1 | Đổi mật khẩu kho khi mất mạng | Báo lỗi, mật khẩu **không** đổi ở bất kỳ đâu |
| SYNC-10 | P1 | **Đăng xuất** khi còn thay đổi chưa đồng bộ | Cảnh báo sẽ mất thay đổi. **Hủy** thì giữ nguyên |
| SYNC-11 | P1 | **Đăng xuất** bình thường rồi đăng nhập lại | Kho trên máy bị xóa khi đăng xuất và tải về đủ khi đăng nhập |
| SYNC-12 | P2 | **Xóa tài khoản**: thử mật khẩu sai trước | Sai thì bị từ chối. Đúng thì xóa cả trên máy chủ và máy, không đăng nhập lại được |
| SYNC-13 | P2 | Nạp dữ liệu mẫu, tạo file CSV giả khoảng 500 dòng rồi nhập, đồng bộ sang máy mới | Đủ số mục, app không treo |

### QMK: quên mật khẩu

Chạy máy chủ cục bộ với thời gian chờ ngắn để thử đặt lại từ thiết bị: `$env:RESET_DELAY="60"; node server/dev/serve.ts 8787`. Các case giữ thời gian chờ mặc định thì không đặt biến này. Mã trong ngoặc là tình huống trong tài liệu thiết kế.

| ID | Ưu tiên | Bước | Kết quả mong đợi |
|---|---|---|---|
| QMK-01 | P1 | Tạo tài khoản, xem ô **Khôi phục tài khoản bằng recovery key** và câu đồng ý điều khoản | Ô khôi phục chọn sẵn, bật tắt đổi dòng giải thích. Hai liên kết trong câu đồng ý mở đúng trang; bấm liên kết không đổi ô chọn |
| QMK-02 | P1 | Tạo tài khoản có bật ô đó; ở máy khác bấm **Quên mật khẩu?**, nhập tên đăng nhập và mã (A1) | Đặt được mật khẩu mới. Nút **Đổi mật khẩu** chỉ bật sau khi đánh dấu đã lưu mã mới. Đủ dữ liệu. Mật khẩu và mã cũ bị từ chối |
| QMK-03 | P1 | Tài khoản không bật ô đó, làm như QMK-02 (A5) | Báo không xác nhận được. Không có gì thay đổi |
| QMK-04 | P1 | Máy còn kho: mở bằng recovery key (A2, A3) | Hỏi **Đặt mật khẩu mới?**. Chọn **Để sau** thì vào app bình thường |
| QMK-05 | P1 | Kho chỉ trên máy: **Quên mật khẩu hiện tại** (A6, B2) | Xác thực lại rồi đặt được ngay |
| QMK-06 | P1 | Tài khoản, `RESET_DELAY=60`: gửi yêu cầu đặt lại, chờ, đặt mật khẩu mới (B1) | Trước giờ không có nút đặt. Sau giờ đặt được; thiết bị khác phải đăng nhập lại |
| QMK-07 | P1 | Gửi yêu cầu trên máy A, xem máy B (D13, D14) | B hiện cảnh báo có tên thiết bị và giờ hiệu lực. Hủy bằng mật khẩu thì cả hai hết cảnh báo |
| QMK-08 | P1 | **Cài đặt → Tài khoản → Khi quên mật khẩu**: bật, tắt hai cách | Đòi mật khẩu. Trạng thái đúng sau khi mở lại màn |
| QMK-09 | P2 | Đang bật khôi phục, tạo mã khôi phục mới, thử cả hai lựa chọn (B3) | **Giữ khôi phục**: hủy ở bước lưu mã thì mã cũ vẫn dùng được. **Tạo mã và tắt khôi phục**: trạng thái chuyển sang tắt |
| QMK-10 | P2 | Mã khôi phục cũ sau khi đã tạo mã mới (D3) | Bị từ chối |
| QMK-11 | P2 | Máy chủ đã từ chối phiên: mở hộp thoại lựa chọn | Có **Quên mật khẩu**, và có hướng dẫn chuyển dữ liệu khi không đặt lại được |
| QMK-12 | P2 | Danh sách thiết bị khi chỉ có một máy | Có cảnh báo một thiết bị |

### UI: giao diện

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| UI-01 | P2 | Đổi ngôn ngữ sang English, sau đó kiểm tra mọi màn | Không còn chữ tiếng Việt do app tạo ra, không có `{p0}` |
| UI-02 | P2 | Đổi sáng, tối và các màu nhấn | Chữ đọc được ở mọi màn |
| UI-03 | P2 | Cỡ chữ hệ thống lớn nhất (`settings put system font_scale 1.3`), màn hình nhỏ, xoay ngang | Không tràn, không mất nút. Sau khi kiểm tra, đặt lại 1.0 |
| UI-04 | P2 | Mở bàn phím ở các màn nhập liệu | Ô đang nhập và nút lưu vẫn dùng được |
| UI-05 | P2 | Bấm liên tiếp nhiều lần nút lưu, tạo tài khoản, đăng nhập; bấm Back giữa chừng | Không tạo trùng, không crash, không mở nhiều hộp thoại |
| UI-06 | P2 | **Nhắc nhở**: đặt mục quá hạn đổi mật khẩu và thẻ sắp hết hạn | Danh sách đúng trạng thái. **Nhắc lại sau 7 ngày** ẩn nhắc đó |

### WEB: bản web chỉ đọc

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| WEB-01 | P1 | Mở `http://localhost:8787/app/`, đăng nhập tài khoản test | Thấy đúng các mục, mã 2FA trùng với app |
| WEB-02 | P2 | Xem, chép, tìm kiếm | Hoạt động đúng, không có chức năng sửa dữ liệu kho |
| WEB-03 | P2 | Xem lịch sử mở khóa và phiên đăng nhập | Hiện đúng. Lần đăng nhập web không được ghi vào lịch sử mở khóa |
| WEB-04 | P1 | Tải lại trang, đăng xuất, bấm Back; kiểm tra console, `localStorage`, `sessionStorage` | Không còn dữ liệu đã giải mã hay mật khẩu. Console không lộ bí mật, không có lỗi |

### WIN: Windows

Chỉ chạy trong Windows Sandbox hoặc tài khoản Windows riêng (quy tắc 3, cách chuẩn bị ở [mục 2.5](#25-windows-sandbox-và-tài-khoản-windows-riêng)). Không có môi trường đó thì ghi `BỎ QUA`. `SYNC-01` cần hai thiết bị: không có thiết bị thứ hai thì ghi `BỎ QUA` cho phần này.

| ID | P | Bước | Mong đợi |
|---|---|---|---|
| WIN-01 | P1 | Build `flutter build windows --release`, sao chép toàn bộ thư mục kết quả vào môi trường test và chạy | App mở được trên máy sạch |
| WIN-02 | P1 | Chạy lại ACC-01, LOCK-01, ITEM-01, BAK-01, BAK-02, SYNC-01 | Như mong đợi của từng case |
| WIN-03 | P2 | Thu nhỏ, phóng to cửa sổ, dùng bàn phím | Bố cục không vỡ |
| WIN-04 | P1 | Mở app khi app đang chạy, kể cả mở nhiều lần cùng lúc | Chỉ có một tiến trình; cửa sổ đang chạy được đưa lên trước |

## 5. AI không test được

Người dùng tự kiểm tra độc lập.

- Vân tay và Windows Hello trên phần cứng thật (emulator chỉ giả lập được một phần).
- Quét QR bằng camera thật.
- Thông báo nhắc nhở trên điện thoại thật khi app đã đóng hoặc máy khởi động lại.
- Quét mã QR xuất ra bằng Google Authenticator thật.
- Nhập file xuất thật từ app khác (**không đưa file thật cho AI**).
- Mã HOTP và Steam Guard với dịch vụ thật.
- Đăng nhập Google Drive (đang bị ẩn trên giao diện).
- Cài đè bản mới lên bản đang dùng mà không mất dữ liệu.
- Đánh giá bảo mật độc lập cho phần mã hóa.

## 6. Mẫu báo cáo

AI ghi báo cáo vào `docs/testing/reports/YYYY-MM-DD.md` (thư mục này không commit). Ảnh chụp và log để cùng thư mục. Không đưa mật khẩu hay mã khôi phục thật vào báo cáo.

```markdown
# Báo cáo test YYYY-MM-DD

- Commit: <git rev-parse --short HEAD>
- Môi trường: <emulator, Android, Windows, trình duyệt>
- Phạm vi: <P1 / toàn bộ / nhóm ...>

## Tổng kết
Đạt: x · Lỗi: y · Bỏ qua: z · Người dùng tự kiểm tra độc lập: n

## Lỗi (nghiêm trọng nhất trước)
### <ID case>: <tiêu đề ngắn>
- Mức độ: Nghiêm trọng (mất/lộ dữ liệu, không vào được app) / Cao / Trung bình / Thấp
- Bước tái hiện:
- Mong đợi:
- Thực tế:
- Bằng chứng: <ảnh, log>
- Tái hiện được: x/y lần

## Kết quả từng case
| ID | Kết quả (ĐẠT / LỖI / BỎ QUA) | Cách kiểm tra | Ghi chú |

## Chỗ tài liệu test không khớp với app
```

Nếu app khác với mô tả trong file này, chưa kết luận đó là lỗi của app: ghi vào mục cuối của báo cáo để người dùng quyết định.

## 7. Cập nhật tài liệu

Khi thêm hoặc đổi tính năng, sửa case tương ứng trong cùng lần thay đổi. Giữ nguyên ID cũ, case mới lấy số tiếp theo.
