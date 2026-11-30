import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vankey/app/vault_controller.dart';
import 'package:vankey/core/vault/models.dart';

/// Đếm số lần mỗi nhóm thay đổi được báo.
class _Counts {
  _Counts(VaultController c) {
    for (final e in {
      'phase': c.phaseChanges,
      'status': c.statusChanges,
      'vault': c.vaultChanges,
      'prefs': c.prefsChanges,
      'appearance': c.appearanceChanges,
      'sync': c.syncChanges,
      'history': c.historyChanges,
    }.entries) {
      e.value.addListener(() => n[e.key] = (n[e.key] ?? 0) + 1);
    }
  }

  final n = <String, int>{};

  /// Các nhóm đã được báo kể từ lần gọi trước.
  Set<String> take() {
    final out = n.keys.toSet();
    n.clear();
    return out;
  }
}

void main() {
  late VaultController c;
  late _Counts counts;

  setUp(() {
    c = VaultController()..debugUnlock();
    counts = _Counts(c);
  });

  tearDown(() => c.dispose());

  Item item(String title) => Item.create(type: ItemType.login, title: title, clock: c.clock);

  test('lần báo đầu tiên: mọi nhóm đều được báo', () {
    final fresh = VaultController();
    final first = _Counts(fresh);
    fresh.debugUnlock();
    expect(first.take(), {'phase', 'status', 'vault', 'prefs', 'appearance', 'sync', 'history'});
    fresh.dispose();
  });

  test('sửa dữ liệu chỉ báo nhóm kho', () {
    c.upsert(item('A'));
    expect(counts.take(), {'vault'});
    c.trash(c.data.items.single);
    expect(counts.take(), {'vault'});
  });

  test('cài đặt danh sách chỉ báo nhóm cài đặt; giao diện chỉ báo nhóm giao diện', () async {
    await c.setGroupBy(GroupBy.type);
    expect(counts.take(), {'prefs'});
    await c.setSortBy(SortBy.updated);
    expect(counts.take(), {'prefs'});
    await c.setTheme('dark');
    expect(counts.take(), {'appearance'});
    await c.setAccent(3);
    expect(counts.take(), {'appearance'});
    await c.setLanguage('en');
    expect(counts.take(), {'appearance'});
  });

  test('báo mà không có gì đổi thì không nhóm nào được báo', () async {
    await c.setTheme(c.themeMode);
    expect(counts.take(), isEmpty);
  });

  test('khóa kho báo phase, trạng thái và kho', () async {
    c.upsert(item('A'));
    counts.take();
    await c.lock();
    expect(counts.take(), containsAll({'phase', 'status', 'vault'}));
    expect(c.phase, Phase.locked);
  });

  testWidgets('phần chỉ nghe giao diện và phase không dựng lại khi sửa mục', (t) async {
    var rootBuilds = 0;
    var listBuilds = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            ListenableBuilder(
              listenable: Listenable.merge([c.appearanceChanges, c.phaseChanges]),
              builder: (_, _) {
                rootBuilds++;
                return const SizedBox();
              },
            ),
            ListenableBuilder(
              listenable: Listenable.merge([c.vaultChanges, c.prefsChanges]),
              builder: (_, _) {
                listBuilds++;
                return Text('${c.data.items.length}');
              },
            ),
          ],
        ),
      ),
    );
    expect((rootBuilds, listBuilds), (1, 1));

    c.upsert(item('A'));
    await t.pump();
    expect((rootBuilds, listBuilds), (1, 2));
    expect(find.text('1'), findsOneWidget);

    // Báo thay đổi ngay lúc gọi; phần ghi file cài đặt (IO thật) không chạy được trong thời gian giả của testWidgets.
    unawaited(c.setTheme('dark'));
    await t.pump();
    expect((rootBuilds, listBuilds), (2, 2));
  });
}
