part of 'vault_controller.dart';

/// Sửa dữ liệu trong kho: mục, thùng rác, thẻ, dữ liệu mẫu.
extension VaultEditing on VaultController {
  // ---- Sửa dữ liệu ----

  void mutate(VaultData Function(VaultData) change) {
    data = change(data);
    data.observeVersions(clock); // mục nhập từ file khác có thể mang phiên bản mới hơn đồng hồ máy này
    _session?.payload = data.toJson();
    if (conflicts.isNotEmpty) {
      final next = pendingConflicts(conflicts, const [], data);
      if (next.length != conflicts.length) unawaited(_setConflicts(next));
    }
    _notify();
    if (_session == null) return; // chưa có phiên (test): không có gì để lưu
    _saveTimer?.cancel();
    // Lần ghi nền hỏng thì lần sửa hoặc lần khóa kế tiếp ghi lại toàn bộ.
    _saveTimer = Timer(Timing.saveDebounce, () => unawaited(_writeNow().catchError((Object _) {})));
    _scheduleSync();
    _scheduleNotifications();
  }

  void upsert(Item item) => mutate((d) => d.upsert(item));
  void trash(Item i) => upsert(i.moveToTrash(clock: clock));
  void restore(Item i) => upsert(i.restore(clock: clock));
  void purge(Item i) => mutate((d) => d.purge(i.id, clock: clock));

  /// Xóa vĩnh viễn mọi mục trong thùng rác.
  void emptyTrash() => mutate((d) {
    var out = d;
    for (final i in d.items.where((i) => i.inTrash)) {
      out = out.purge(i.id, clock: clock);
    }
    return out;
  });

  /// Thêm bộ dữ liệu mẫu (giả) để xem giao diện. Trả về số mục đã thêm.
  int addDemoData() {
    final items = buildDemoItems(clock);
    mutate((d) {
      var out = d;
      for (final i in items) {
        out = out.upsert(i);
      }
      return out;
    });
    return items.length;
  }

  /// Các mục mẫu còn nguyên như lúc nạp (kể cả trong thùng rác). Mục mẫu đã bị sửa thì coi là của người dùng, không tính.
  List<Item> get demoItems {
    final sigs = buildDemoItems(HlcClock(node: 'demo')).map(_demoSig).toSet();
    return data.items.where((i) => sigs.contains(_demoSig(i))).toList();
  }

  /// Xóa hẳn các mục mẫu (xóa cả trên máy khác khi đồng bộ). Trả về số mục đã xóa.
  int removeDemoData() {
    final ids = demoItems.map((i) => i.id).toList();
    if (ids.isEmpty) return 0;
    mutate((d) {
      var out = d;
      for (final id in ids) {
        out = out.purge(id, clock: clock);
      }
      return out;
    });
    return ids.length;
  }

  /// Các nhóm đang có (từ mục chưa vào thùng rác), sắp theo tên.
  List<String> get groups => ({
    ...data.items
        .where((i) => !i.inTrash && i.group.isNotEmpty)
        .map((i) => i.group),
    ...extraTags,
  }).toList()..sort();

  /// Tạo thẻ mới (chưa gắn mục nào). Tên đã có thì không làm gì.
  Future<void> addTag(String name) {
    final n = name.trim();
    if (n.isEmpty || groups.contains(n)) return Future.value();
    return _updateSettings(() => _settings.extraTags = [...extraTags, n]);
  }

  int countInGroup(String g) =>
      data.items.where((i) => !i.inTrash && i.group == g).length;

  /// Đổi tên nhóm (kể cả mục trong thùng rác, để khôi phục không mất nhóm). Trùng tên nhóm khác thì gộp vào.
  void renameGroup(String from, String to) {
    final name = to.trim();
    if (name.isEmpty || name == from) return;
    if (extraTags.contains(from)) {
      unawaited(
        _updateSettings(
          () =>
              _settings.extraTags = {for (final t in extraTags) t == from ? name : t}
                  .toList(),
        ),
      );
    }
    mutate((d) {
      var out = d;
      for (final i in d.items.where((i) => i.group == from)) {
        out = out.upsert(i.edit(clock: clock, group: name));
      }
      return out;
    });
  }

  /// Xóa nhóm: các mục KHÔNG bị xóa, chỉ thành "không nhóm".
  void deleteGroup(String g) {
    if (extraTags.contains(g)) {
      unawaited(
        _updateSettings(
          () => _settings.extraTags = extraTags.where((t) => t != g).toList(),
        ),
      );
    }
    mutate((d) {
      var out = d;
      for (final i in d.items.where((i) => i.group == g)) {
        out = out.upsert(i.edit(clock: clock, group: ''));
      }
      return out;
    });
  }

  void toggleFavorite(Item i) =>
      upsert(i.edit(clock: clock, favorite: !i.favorite));

  /// HOTP: tăng bộ đếm để lấy mã kế tiếp.
  void hotpNext(Item i) {
    final t = i.totp;
    if (t == null || !t.isHotp) return;
    upsert(
      i.edit(
        clock: clock,
        totp: t.copyWith(counter: t.counter + 1),
      ),
    );
  }

  void changePassword(Item i, String newPassword) =>
      upsert(i.changePassword(newPassword, clock: clock));
}

/// Dấu nhận dạng mục mẫu: loại, tên và các trường (bỏ trường ngày hết hạn vì nó tính theo ngày nạp).
String _demoSig(Item i) =>
    '${i.type.name}|${i.title}|${i.fields.where((f) => f.key != 'expiry').map((f) => '${f.key}=${f.label}=${f.value}').join(';')}';
