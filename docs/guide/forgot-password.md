# Quên mật khẩu VanKey

Tài liệu này giải thích cách chuẩn bị và cách lấy lại quyền truy cập khi quên mật khẩu. Chữ **in đậm** là tên nút hoặc mục trong app.

**Đang quên mật khẩu?** Đọc [Làm ngay](#làm-ngay) trước, rồi chọn cách ở [mục 3](#3-chọn-cách-lấy-lại).

## Mục lục

1. [Các khái niệm cần biết](#1-các-khái-niệm-cần-biết)
2. [Chuẩn bị trước khi quên](#2-chuẩn-bị-trước-khi-quên)
3. [Chọn cách lấy lại](#3-chọn-cách-lấy-lại)
4. [Cách 1: Khôi phục bằng recovery key](#4-cách-1-khôi-phục-bằng-recovery-key)
5. [Cách 2: Đặt lại từ thiết bị (chờ 48 giờ)](#5-cách-2-đặt-lại-từ-thiết-bị-chờ-48-giờ)
6. [Kho không dùng tài khoản máy chủ](#6-kho-không-dùng-tài-khoản-máy-chủ)
7. [Chuyển dữ liệu sang tài khoản mới](#7-chuyển-dữ-liệu-sang-tài-khoản-mới)
8. [Dùng nhiều thiết bị sau khi đổi mật khẩu](#8-dùng-nhiều-thiết-bị-sau-khi-đổi-mật-khẩu)
9. [Thông báo và cảnh báo trong app](#9-thông-báo-và-cảnh-báo-trong-app)
10. [Câu hỏi thường gặp](#10-câu-hỏi-thường-gặp)

## Làm ngay

Nếu còn **bất kỳ thiết bị nào đang mở được VanKey** (đang mở sẵn, hoặc mở được bằng vân tay hay Windows Hello), thì trên thiết bị đó, cho tới khi lấy lại xong:

- **Không** bấm **Đăng xuất** hoặc **Đổi tài khoản**.
- **Không** gỡ app, không xóa dữ liệu app.
- **Không** đổi vân tay, khuôn mặt hay PIN của máy.
- Nếu máy đang mở sẵn mà **không** mở được bằng vân tay hay Windows Hello: đừng khóa kho.

## 1. Các khái niệm cần biết

| Tên | Là gì | Dùng để làm gì |
|---|---|---|
| **Mật khẩu** | Mật khẩu bạn đặt khi tạo tài khoản hoặc kho. Với tài khoản máy chủ, một mật khẩu dùng cho cả đăng nhập và mở kho | Đăng nhập, mở khóa |
| **Recovery key** (mã khôi phục) | 24 ký tự app cấp, dạng `XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`. Chỉ hiện **một lần** | Mở kho khi quên mật khẩu |
| **Vân tay, Windows Hello** | Xác thực của chính thiết bị | Mở nhanh trên **thiết bị đó**. Không đăng nhập được trên máy khác |
| **Tên đăng nhập** | Tên tài khoản máy chủ | Cần khi đăng nhập hoặc khôi phục trên máy mới |

VanKey **không có email đặt lại mật khẩu**. Máy chủ và nhà phát triển không đọc được kho, nên không ai đặt lại hộ được.

Recovery key **tự nó chỉ mở kho đang có trên thiết bị hoặc trong file sao lưu**. Muốn dùng nó để lấy lại tài khoản từ một máy mới, phải bật [Cách 1](#4-cách-1-khôi-phục-bằng-recovery-key) **từ trước**.

## 2. Chuẩn bị trước khi quên

Làm một lần, khi vẫn còn nhớ mật khẩu:

- [ ] **Lưu recovery key ngoài điện thoại và máy tính**, ví dụ ghi vào [sổ khôi phục](https://github.com/kivie9/VanKey/blob/main/docs/guide/recovery-sheet.md). Ghi cả tên đăng nhập và địa chỉ máy chủ.
- [ ] Vào **Cài đặt → Tài khoản → Khi quên mật khẩu** và kiểm tra hai công tắc (bảng dưới).
- [ ] Bật mở khóa bằng vân tay hoặc Windows Hello.
- [ ] Đăng nhập trên **ít nhất hai thiết bị**, nếu có.
- [ ] Thỉnh thoảng **Xuất và sao lưu → Sao lưu mã hóa (.vkv)**.

| Công tắc | Mặc định | Ý nghĩa khi bật |
|---|---|---|
| **Khôi phục bằng recovery key** | **Bật** khi tạo tài khoản (bỏ chọn được). Tài khoản tạo trước đó: **tắt** | Tên đăng nhập và recovery key đủ để đặt mật khẩu mới **ngay**, trên bất kỳ máy nào |
| **Đặt lại mật khẩu từ thiết bị này** | **Bật** | Thiết bị đang đăng nhập và mở được kho đặt được mật khẩu mới **sau 48 giờ**. Công tắc này áp dụng cho cả tài khoản |

**Cân nhắc trước khi bật Khôi phục bằng recovery key:** ai có **cả** tên đăng nhập **lẫn** recovery key sẽ chiếm được tài khoản và đọc được toàn bộ kho. Hãy cất mã cẩn thận như mật khẩu.

Khi tạo tài khoản, ô **Khôi phục tài khoản bằng recovery key** được chọn sẵn. Bỏ chọn nếu không muốn.

**Sau khi cập nhật app:** hãy mở khóa bằng **mật khẩu** ít nhất một lần khi có mạng. App cần lúc này để chuẩn bị cách "Đặt lại từ thiết bị". Người đã quên mật khẩu từ trước khi cập nhật sẽ không dùng được cách đó.

## 3. Chọn cách lấy lại

Trả lời lần lượt, dừng ở câu đầu tiên đúng:

| # | Câu hỏi | Nếu đúng |
|---|---|---|
| 1 | Kho **không** dùng tài khoản máy chủ (chỉ trên máy, Google Drive hoặc thư mục), và bạn còn mở được hoặc còn recovery key? | [Mục 6](#6-kho-không-dùng-tài-khoản-máy-chủ) |
| 2 | Bạn còn recovery key **mới nhất** và đã bật **Khôi phục bằng recovery key** từ trước? | [Cách 1](#4-cách-1-khôi-phục-bằng-recovery-key): xong ngay |
| 3 | Còn thiết bị **đang đăng nhập** và **mở được kho**? | [Cách 2](#5-cách-2-đặt-lại-từ-thiết-bị-chờ-48-giờ): chờ 48 giờ, giữ nguyên tài khoản |
| 4 | Còn thiết bị mở được kho (kể cả thiết bị cũ còn mở bằng mật khẩu cũ mà bạn nhớ) nhưng Cách 2 báo không dùng được? Hoặc còn file sao lưu `.vkv` mà bạn nhớ mật khẩu hay recovery key **của lúc tạo file**? | [Chuyển sang tài khoản mới](#7-chuyển-dữ-liệu-sang-tài-khoản-mới) |
| 5 | Không còn gì kể trên | **Không lấy lại được dữ liệu.** Dùng mã dự phòng của từng dịch vụ để vào lại, rồi tạo kho mới |

Không chắc đã bật Cách 1 hay chưa thì cứ thử. Thử không làm thay đổi hay mất dữ liệu. Nhập sai nhiều lần sẽ phải chờ.

## 4. Cách 1: Khôi phục bằng recovery key

**Cần:** tên đăng nhập, recovery key mới nhất, mạng, đúng máy chủ. Tính năng phải được bật **từ trước**.

### 4.1 Trên máy mới

1. Ở màn đăng nhập, kiểm tra dòng **Máy chủ** ở cuối màn hình, rồi bấm **Quên mật khẩu?**.
2. Nhập tên đăng nhập và recovery key, bấm **Tiếp tục**.
3. Nhập mật khẩu mới hai lần, bấm **Tiếp tục**.
4. App hiện **recovery key mới**. **Lưu mã này.** Mã cũ sắp hết hiệu lực.
5. Đánh dấu **Tôi đã lưu mã khôi phục ở nơi an toàn**, bấm **Đổi mật khẩu**.

Dữ liệu đã đồng bộ được tải về. Trước khi bấm **Đổi mật khẩu**, chưa có gì thay đổi: bạn có thể quay lại bất cứ lúc nào.

### 4.2 Trên máy còn kho

1. Ở màn khóa, bấm **Quên mật khẩu? Dùng mã khôi phục**, nhập mã, bấm **Mở khóa**.
2. Khi app hỏi **Đặt mật khẩu mới?**, chọn **Đặt mật khẩu mới**. Nếu thay vào đó app báo máy chủ từ chối phiên đăng nhập, chọn **Quên mật khẩu** trong hộp thoại đó.
3. Ở thẻ **Dùng recovery key (hiệu lực ngay)**, bấm **Nhập recovery key**, rồi làm theo bước 2 đến 5 của mục 4.1.

Cách này giữ cả những thay đổi trên máy chưa kịp đồng bộ.

**Sau khi xong:** mọi thiết bị khác bị đăng xuất. Xem [mục 8](#8-dùng-nhiều-thiết-bị-sau-khi-đổi-mật-khẩu).

## 5. Cách 2: Đặt lại từ thiết bị (chờ 48 giờ)

**Không cần** mật khẩu cũ. Tài khoản và dữ liệu giữ nguyên.

**Cần:**

- Thiết bị đang đăng nhập và mở được kho.
- Một cách xác thực: vân tay trên Android, Windows Hello (khuôn mặt, vân tay hoặc PIN) trên Windows, hoặc recovery key. Trên Android không có vân tay thì cần recovery key.
- Phiên đăng nhập còn hạn lâu hơn 48 giờ. Mỗi lần đăng nhập có hạn 90 ngày.

**Vì sao phải chờ?** Để nếu người khác cầm được máy của bạn và gửi yêu cầu, bạn có 48 giờ để hủy.

### 5.1 Gửi yêu cầu

1. Vào **Cài đặt → Tài khoản → Khi quên mật khẩu → Quên mật khẩu hiện tại**.
2. Ở thẻ **Đặt lại từ máy này (chờ 48 giờ)**, bấm **Gửi yêu cầu đặt lại** và xác thực.
3. App có thể yêu cầu xác thực thêm để bật mở khóa bằng vân tay hoặc Windows Hello, nhằm bảo đảm sau 48 giờ bạn còn mở được kho. Nếu app báo không bật được, chỉ tiếp tục khi chắc chắn còn cách khác để mở (recovery key, hoặc chế độ **Không tự khóa**).
4. App hiện thời điểm được đặt mật khẩu mới.

### 5.2 Trong lúc chờ

- Giữ nguyên thiết bị đó như ở phần [Làm ngay](#làm-ngay).
- **Đăng nhập bằng mật khẩu cũ ở bất kỳ đâu sẽ hủy yêu cầu.** Đổi mật khẩu hoặc xác nhận mật khẩu trong các cài đặt tài khoản cũng vậy.
- Chỉ có một yêu cầu cho mỗi tài khoản.

### 5.3 Đặt mật khẩu mới

Từ thời điểm đã hẹn, bạn có **7 ngày** để hoàn tất. Quá hạn thì gửi yêu cầu mới.

1. Mở lại **Quên mật khẩu hiện tại**, **trên đúng thiết bị đã gửi yêu cầu**. Nếu màn này đang mở sẵn, quay lại rồi mở lại.
2. Bấm **Đặt mật khẩu mới**, xác thực, nhập mật khẩu mới hai lần, bấm **Đặt**.

Recovery key **không đổi**. Mọi thiết bị khác bị đăng xuất. Nếu trước đó bạn không còn recovery key, hãy tạo mã mới ngay (xem [câu hỏi thường gặp](#10-câu-hỏi-thường-gặp)).

### 5.4 Khi Cách 2 không dùng được

| App báo | Nghĩa và việc cần làm |
|---|---|
| Máy chủ không còn chấp nhận phiên đăng nhập này nên không đặt lại từ máy này được | Thiết bị đã bị gỡ hoặc phiên hết hạn. Dùng Cách 1 hoặc [mục 7](#7-chuyển-dữ-liệu-sang-tài-khoản-mới) |
| Tài khoản đã tắt đặt lại mật khẩu từ thiết bị | Công tắc đã tắt, muốn bật lại phải có mật khẩu. Dùng Cách 1 hoặc mục 7 |
| Chưa dùng được: tài khoản chưa đăng ký cách này khi bạn còn nhập mật khẩu | App chưa kịp chuẩn bị trước khi bạn quên. Dùng Cách 1 hoặc mục 7 |
| Không kết nối được máy chủ | Có mạng rồi bấm **Thử lại** |
| Máy chủ chưa hỗ trợ chức năng này | Người quản lý máy chủ cần cập nhật máy chủ |

## 6. Kho không dùng tài khoản máy chủ

Áp dụng cho kho chỉ trên máy, hoặc đồng bộ qua Google Drive hay thư mục. Đặt lại được **ngay**, không phải chờ.

1. Mở kho. Nếu đang khóa, dùng vân tay, Windows Hello, hoặc **Quên mật khẩu? Dùng mã khôi phục**.
2. Nếu app hỏi **Đặt mật khẩu mới?**, chọn nút đó. Nếu không, vào **Cài đặt → Tài khoản → Quên mật khẩu hiện tại**.
3. Bấm **Đặt mật khẩu mới**, xác thực, nhập mật khẩu mới.

Không mở được kho trên máy nào và không còn recovery key: chỉ còn file sao lưu cũ mà bạn mở được, nếu có.

## 7. Chuyển dữ liệu sang tài khoản mới

Dùng khi không đặt lại được tài khoản cũ nhưng còn thiết bị mở được kho, hoặc còn file `.vkv`.

**Trên thiết bị còn mở được kho:**

1. Nếu không còn recovery key: **Cài đặt → Tài khoản → Mã khôi phục**, tạo mã mới và **lưu lại**. Nếu app cho chọn, bấm **Tạo mã và tắt khôi phục**.
2. **Cài đặt → Dữ liệu → Xuất và sao lưu → Sao lưu mã hóa (.vkv)**, lưu file.

Bước 1 yêu cầu xác thực. Nếu đã quên cả mật khẩu lẫn recovery key thì chỉ vân tay hoặc Windows Hello qua được bước này.

**Rồi, trên một thiết bị khác hoặc sau khi đã có file:**

3. Tạo **tài khoản mới** (tên khác nếu tài khoản cũ còn) hoặc kho mới.
4. **Cài đặt → Dữ liệu → Nhập dữ liệu → Chọn file**, chọn file `.vkv`, nhập mật khẩu hoặc recovery key **của lúc tạo file**.
5. So số mục và thử vài mã 2FA, chờ đồng bộ xong.
6. Chỉ khi đã đủ dữ liệu mới xóa kho cũ và file.

Mục đang nằm trong thùng rác và lịch sử mở khóa **không đi theo** file. Nếu chỉ có một thiết bị, đừng đăng xuất nó trước khi đã chắc file mở được; đăng xuất sẽ xóa kho trên máy.

## 8. Dùng nhiều thiết bị sau khi đổi mật khẩu

Đây là chỗ dễ nhầm nhất. Thiết bị khác **không tự biết mật khẩu mới**: kho lưu trên nó vẫn khóa bằng **mật khẩu cũ** cho tới khi đăng nhập lại.

| Trên thiết bị còn lại, màn hình đang hiện | Nhập mật khẩu nào |
|---|---|
| **Kho đang khóa** | **Mật khẩu cũ** (hoặc vân tay, Windows Hello nếu đã bật) |
| **Đăng nhập** hoặc **Đăng nhập máy chủ** | **Mật khẩu mới** |
| Sau khi đã đăng nhập lại thành công | Từ đó chỉ dùng **mật khẩu mới** |

Các bước trên thiết bị còn lại:

1. Mở khóa bằng **mật khẩu cũ**.
2. App báo **Máy chủ không còn chấp nhận phiên đăng nhập này**. Bấm **Đăng nhập lại**.
3. Nhập **mật khẩu mới**. Dữ liệu trên máy được giữ và gộp với máy chủ.

Không nhớ mật khẩu cũ: mở bằng recovery key mà thiết bị đó đang nhận (nếu bạn đã đổi mã nhưng thiết bị chưa đồng bộ thì là **mã cũ**).

Trong hộp thoại đó, các lựa chọn còn lại:

| Nút | Khi nào dùng |
|---|---|
| **Quên mật khẩu** | Không biết mật khẩu hiện tại của tài khoản |
| **Tạo lại tài khoản** | Tài khoản **không còn** trên máy chủ |
| **Xuất bản sao lưu** | Muốn giữ một bản trước khi quyết định |
| **Chỉ dùng trên máy này** | Muốn ngừng đồng bộ. Kho trên máy giữ nguyên |
| **Để sau** | Chưa quyết định. Dải nhắc vẫn còn để mở lại |

Không lựa chọn nào trong hộp thoại này xóa kho. Nút **Đăng xuất** trong Cài đặt thì **có xóa** kho trên máy.

## 9. Thông báo và cảnh báo trong app

| Thông báo | Nghĩa | Việc cần làm |
|---|---|---|
| **Thiết bị "…" đã yêu cầu đặt lại mật khẩu… Không phải bạn? Bấm để hủy.** | Có thiết bị khác của tài khoản đang chờ đặt mật khẩu mới | Nếu là bạn: không cần làm gì. Nếu không phải: bấm vào, chọn **Hủy yêu cầu** và nhập mật khẩu, hoặc gỡ thiết bị đó trong **Thiết bị đã đăng nhập**. Sau đó đổi mật khẩu, và đổi PIN của thiết bị có thể đã lộ |
| **Đang chờ đặt lại mật khẩu, đặt được từ …** | Yêu cầu do thiết bị này gửi | Chờ đến giờ. Muốn bỏ thì bấm vào và chọn **Hủy yêu cầu** |
| **Đã đặt được mật khẩu mới. Bấm để tiếp tục.** | Đã hết thời gian chờ | Làm [mục 5.3](#53-đặt-mật-khẩu-mới) |
| **Máy chủ đã từ chối phiên của máy này… mở bằng mật khẩu cũ** (ở màn khóa) | Thiết bị chưa nhận mật khẩu mới | Làm theo [mục 8](#8-dùng-nhiều-thiết-bị-sau-khi-đổi-mật-khẩu) |
| **Dữ liệu khóa trên máy chủ không xác thực được** | Phần khóa trên máy chủ đã bị thay theo cách app không tin được. Thường do một thiết bị còn dùng bản cũ vừa đổi mật khẩu; cũng có thể do tài khoản bị truy cập trái phép. Kho trên máy này vẫn an toàn | Nếu vừa đổi mật khẩu hay mã trên thiết bị bản cũ: **cập nhật thiết bị đó**, đừng bấm sửa. Nếu không: bấm vào, chọn **Sửa từ máy này**, rồi đổi mật khẩu |
| **Lâu rồi bạn chưa nhập mật khẩu** / **Bạn còn giữ recovery key không?** | Lời nhắc kiểm tra định kỳ (14 ngày và 90 ngày). Không chặn việc dùng app | **Kiểm tra** để thử, **Để sau** để hỏi lại sau 7 ngày |
| **Chỉ có một thiết bị đăng nhập** | Mất máy này thì ít đường lấy lại | Đăng nhập thêm thiết bị hoặc xuất bản sao lưu |
| **Không xác nhận được tên đăng nhập và mã khôi phục** | Sai tên, sai mã, mã đã bị thay, sai máy chủ, hoặc tài khoản chưa bật Cách 1. App cố ý không nói rõ là lỗi nào | Kiểm tra lần lượt từng nguyên nhân. Chưa bật Cách 1 thì xem Cách 2 |
| **Tên đăng nhập hoặc mật khẩu không đúng** | Thường gặp khi nhập **mật khẩu cũ** sau khi đã đổi | Nhập mật khẩu mới nhất. Bấm nút mắt để xem mình đã nhập gì |

## 10. Câu hỏi thường gặp

**Tạo recovery key mới thế nào?**
**Cài đặt → Tài khoản → Mã khôi phục**. Mã cũ hết hiệu lực. Nếu đang bật Cách 1, app cho chọn:

| Lựa chọn | Cần | Kết quả |
|---|---|---|
| **Giữ khôi phục** | Mật khẩu và mạng | Cách 1 vẫn bật, dùng mã mới. Hủy ở bước lưu mã thì mã cũ vẫn dùng được |
| **Tạo mã và tắt khôi phục** | Xác thực trên thiết bị | Dùng khi quên mật khẩu hoặc không có mạng. Cách 1 bị tắt cho tới khi bạn bật lại bằng mật khẩu |

File sao lưu tạo **trước đó** vẫn mở bằng mã cũ.

**Tôi quên cả tên đăng nhập.**
Còn thiết bị mở được kho: xem tên trong **Cài đặt → Tài khoản**. Không còn thiết bị nào: không khôi phục được tài khoản, vì máy chủ không có chức năng nhắc tên.

**Mở được bằng vân tay thì cần gì đặt lại?**
Vân tay chỉ có tác dụng trên máy đó. Máy mới, việc đổi mật khẩu thông thường, hoặc việc đổi vân tay trên máy đều cần mật khẩu. Hãy đặt lại khi máy còn mở được.

**Bản web có đặt lại mật khẩu được không?**
Không. Bản web chỉ đọc. Dùng app Android hoặc Windows.

**Người khác lấy được điện thoại của tôi thì sao?**
Người mở được VanKey trên máy (ví dụ biết PIN) đã đọc được kho. Với Cách 2, họ còn có thể đổi mật khẩu tài khoản sau 48 giờ nếu không ai hủy. App chỉ cảnh báo **bên trong app** trên các thiết bị đang đồng bộ, không gửi email hay tin nhắn. Hãy gỡ thiết bị bị mất trong **Thiết bị đã đăng nhập** càng sớm càng tốt. Nếu không muốn có rủi ro này, tắt **Đặt lại mật khẩu từ thiết bị này**, và chấp nhận mất đường lấy lại đó.

**Cập nhật app cần lưu ý gì?**
Cập nhật **mọi thiết bị trong cùng một đợt**. Sau đó mở khóa bằng mật khẩu một lần khi có mạng.
