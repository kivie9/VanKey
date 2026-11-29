-- Đồng bộ theo từng mục (docs/technical/sync-v2.md). Thay bảng `vaults` (cả kho một dòng).
-- XÓA kho kiểu cũ trên máy chủ: lúc chuyển chưa có dữ liệu thật, thiết bị đã đăng nhập sẽ tải kho của nó lên lại.
CREATE TABLE IF NOT EXISTS vault_meta (
  user_id        TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  vault_id       TEXT NOT NULL,
  header         TEXT NOT NULL,     -- JSON header của file .vkv (khe khóa đã bọc, không có dữ liệu)
  header_version INTEGER NOT NULL,
  key_epoch      INTEGER NOT NULL,  -- tăng khi đổi vault key
  seq            INTEGER NOT NULL   -- số thứ tự của lần ghi gần nhất
);

CREATE TABLE IF NOT EXISTS vault_records (
  user_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  record_id  TEXT NOT NULL,
  rev        INTEGER NOT NULL,      -- phiên bản của riêng dòng này (chống ghi đè)
  seq        INTEGER NOT NULL,      -- vault_meta.seq tại lần ghi
  blob       BLOB NOT NULL,         -- nonce || bản mã || tag
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, record_id)
);
CREATE INDEX IF NOT EXISTS vault_records_seq ON vault_records(user_id, seq);

DROP TABLE IF EXISTS vaults;
