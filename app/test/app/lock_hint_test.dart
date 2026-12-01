// Màn khóa của máy bị từ chối phiên phải nói rằng máy này có thể còn dùng mật khẩu cũ.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/screens/unlock_screen.dart';
import 'package:vankey/app/vault_controller.dart';

const _hint = 'Máy chủ đã từ chối phiên của máy này. Nếu bạn vừa đổi mật khẩu ở máy khác, hãy mở bằng mật khẩu cũ, rồi đăng nhập lại bằng mật khẩu mới.';

void main() {
  testWidgets('chỉ hiện lời nhắc mật khẩu cũ khi máy chủ đã từ chối phiên', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 1100));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = VaultController();
    addTearDown(c.dispose);
    await t.pumpWidget(MaterialApp(home: UnlockScreen(controller: c)));
    expect(find.text(_hint), findsNothing);

    c.debugRejectSession('nguoi.dung');
    await t.pump();
    expect(find.text(_hint), findsOneWidget);
  });
}
