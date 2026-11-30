import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app/screens/home_screen.dart';
import 'app/screens/onboarding_screen.dart';
import 'app/screens/unlock_screen.dart';
import 'app/i18n.dart';
import 'app/theme.dart';
import 'app/vault_controller.dart';
import 'app/constants.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Giới hạn bộ nhớ đệm ảnh (logo thương hiệu, ảnh nền...) để không giữ quá nhiều khi dùng lâu.
  final cache = PaintingBinding.instance.imageCache;
  cache.maximumSize = 100;
  cache.maximumSizeBytes = 32 << 20; // 32 MB
  _registerFontLicenses();
  runApp(const VanKeyApp());
}

/// Phông chữ đóng gói trong assets không tự có trong trang giấy phép (chỉ gói pub mới có), nên thêm tay.
void _registerFontLicenses() {
  const fonts = {'Inter': 'OFL-Inter.txt', 'Space Grotesk': 'OFL-SpaceGrotesk.txt', 'JetBrains Mono': 'OFL-JetBrainsMono.txt'};
  LicenseRegistry.addLicense(() async* {
    for (final e in fonts.entries) {
      yield LicenseEntryWithLineBreaks([e.key], await rootBundle.loadString('assets/fonts/${e.value}'));
    }
  });
}

class VanKeyApp extends StatefulWidget {
  const VanKeyApp({super.key});

  @override
  State<VanKeyApp> createState() => _VanKeyAppState();
}

class _VanKeyAppState extends State<VanKeyApp> with WidgetsBindingObserver {
  final _controller = VaultController();
  var _nav = GlobalKey<NavigatorState>();
  String? _navLang;
  Phase _lastPhase = Phase.loading;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Giữ lại khung hình đầu tới khi biết giao diện đã chọn: vẽ sớm sẽ lóe nền sáng mặc định trước khi sang tối.
    // Trên Windows, cửa sổ cũng chỉ hiện khi có khung hình đầu.
    WidgetsBinding.instance.deferFirstFrame();
    var held = true;
    void showFirstFrame() {
      if (!held) return;
      held = false;
      WidgetsBinding.instance.allowFirstFrame();
    }

    // whenComplete: khởi động lỗi giữa chừng cũng không để cửa sổ ẩn mãi.
    _controller.init(onSettingsLoaded: showFirstFrame).whenComplete(showFirstFrame);
    _controller.phaseChanges.addListener(() {
      // Khóa kho hoặc đăng xuất thì đóng mọi màn đang mở (chi tiết, sửa, cài đặt...).
      if (_controller.phase != Phase.unlocked && _lastPhase == Phase.unlocked) {
        _nav.currentState?.popUntil((r) => r.isFirst);
      }
      _lastPhase = _controller.phase;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _controller.onBackground();
      case AppLifecycleState.resumed:
        _controller.onForeground();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  /// ThemeData theo (độ sáng, màu nhấn): dựng một lần, không tạo lại mỗi khi MaterialApp dựng lại.
  final _themes = <(Brightness, int), ThemeData>{};
  ThemeData _theme(Brightness b) => _themes.putIfAbsent((b, _controller.accent), () => AppTheme.build(b, _controller.accent));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        // Chỉ những gì MaterialApp dùng: sửa mục hay đồng bộ không dựng lại cả app. Màn hình tự nghe phần nó cần.
        listenable: Listenable.merge([_controller.appearanceChanges, _controller.phaseChanges]),
        builder: (context, _) {
          Lang.set(Lang.resolve(_controller.language, WidgetsBinding.instance.platformDispatcher.locale.languageCode));
          // Navigator phải đổi khóa cùng MaterialApp: giữ GlobalKey cũ thì nó được chuyển sang cây mới cùng các
          // màn cũ, và app kẹt ở vòng quay khởi động khi ngôn ngữ đã lưu khác ngôn ngữ hệ thống.
          if (_navLang != Lang.current) {
            _navLang = Lang.current;
            _nav = GlobalKey<NavigatorState>();
          }
          return MaterialApp(
          key: ValueKey(Lang.current), // đổi ngôn ngữ thì dựng lại toàn bộ để mọi chữ cập nhật
          navigatorKey: _nav,
          title: AppInfo.name,
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: switch (_controller.themeMode) {
            ThemeCode.light => ThemeMode.light,
            ThemeCode.dark => ThemeMode.dark,
            _ => ThemeMode.system,
          },
          home: switch (_controller.phase) {
            Phase.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
            Phase.onboarding => OnboardingScreen(controller: _controller),
            Phase.locked => UnlockScreen(controller: _controller),
            Phase.unlocked => HomeScreen(controller: _controller),
          },
        );
        },
      );
}
