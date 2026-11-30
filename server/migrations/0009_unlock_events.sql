-- Lịch sử mở khóa: mỗi sự kiện một dòng, tách khỏi kho. `blob` được mã hóa trên máy người dùng (docs/technical/sync.md),
-- máy chủ chỉ biết nó thuộc tài khoản nào và được gửi lên lúc nào. Chỉ thêm, không sửa; mỗi tài khoản giữ số dòng
-- giới hạn (MAX_UNLOCK_EVENTS trong src/handler.ts). Không nằm trong bản sao lưu R2.
CREATE TABLE IF NOT EXISTS unlock_events (
  seq        INTEGER PRIMARY KEY AUTOINCREMENT,  -- thứ tự máy chủ nhận
  user_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  event_id   TEXT NOT NULL,                      -- máy gửi tự sinh: gửi lại không tạo dòng trùng
  created_at INTEGER NOT NULL,
  blob       BLOB NOT NULL,                      -- nonce || bản mã || tag
  UNIQUE (user_id, event_id)
);
CREATE INDEX IF NOT EXISTS unlock_events_user ON unlock_events(user_id, seq);
